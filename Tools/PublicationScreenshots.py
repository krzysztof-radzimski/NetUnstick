#!/usr/bin/env python3
"""Zrzuty widoków SwiftUI w osobnych procesach XCTest bez uruchamiania aplikacji."""
import argparse
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile

from Localization import ROOT, catalog, string_file


def compile_tests(work):
    # Samodzielny pakiet testów nie ma gospodarza TEST_HOST ani dostępu do interfejsu aplikacji.
    package = ROOT / "Packages/NetUnstickKit"
    build = ["xcrun", "swift", "build", "--package-path", package, "--configuration", "debug"]
    subprocess.run(build, check=True)
    lib = Path(subprocess.check_output([*build, "--show-bin-path"], text=True).strip())
    dev = Path(subprocess.check_output(["xcrun", "--show-sdk-platform-path"], text=True).strip()) / "Developer"
    tests = work / "NativeViews.xctest"
    binary = tests / "Contents/MacOS/NativeViews"
    binary.parent.mkdir(parents=True)
    sources = [p for p in sorted((ROOT / "NetUnstick").rglob("*.swift")) if p.name != "NetUnstickApp.swift"]
    subprocess.run([
        "xcrun", "swiftc", "-whole-module-optimization", "-Onone", "-emit-library", "-DDEBUG",
        "-module-name", "NativeViews", "-target", "arm64-apple-macos14.0", "-parse-as-library",
        "-I", lib, "-L", lib, "-lNetUnstickRepair", "-lNetUnstickNetwork", "-lNetUnstickCore",
        "-F", dev / "Library/Frameworks", "-L", dev / "usr/lib", "-framework", "XCTest",
        "-Xlinker", "-rpath", "-Xlinker", dev / "Library/Frameworks",
        "-Xlinker", "-rpath", "-Xlinker", dev / "usr/lib",
        "-o", binary, *sources, ROOT / "Tools/PublicationTests/PublicationTests.swift",
    ], check=True)
    return tests


def capture(app, output):
    if output.exists():
        raise FileExistsError(f"Wybierz nowy katalog na zrzuty. Istnieje już {output}")
    _, translations = catalog()
    bundle = "NetUnstickKit_NetUnstickCore.bundle"
    resources = app / "Contents/Resources" / bundle / "Contents/Resources"
    output.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        gallery = work / "gallery"
        gallery.mkdir()
        tests = compile_tests(work)
        for language, texts in sorted(translations.items()):
            # Osobny pakiet zasobów zapobiega mieszaniu języków w pamięci podręcznej Foundation.
            source = resources / f"{language}.lproj"
            if (source / "Localizable.strings").read_text() != string_file(texts):
                raise ValueError(f"{language}: tłumaczenia w zbudowanej aplikacji różnią się od katalogu")
            override = work / language
            shutil.copytree(source, override / bundle / source.name)
            env = dict(os.environ, PACKAGE_RESOURCE_BUNDLE_PATH=str(override), PUBLICATION_ICON=str(app),
                       PUBLICATION_LANGUAGE=language, PUBLICATION_DIRECTORY=str(gallery),
                       PUBLICATION_TITLE=texts["state_healthy"])
            subprocess.run(["xcrun", "xctest", tests], env=env, check=True, timeout=60)

        files = {f"{lang}.png" for lang in translations}
        extras = {"ready-pl.png", "device-pl.png", "recheck-pl.png", "dark-pl.png"}
        if {p.name for p in gallery.iterdir()} != files | extras:
            raise ValueError("Niekompletna lub nieoczekiwana zawartość galerii")
        for path in gallery.glob("*.png"):
            with path.open("rb") as image:
                header = image.read(24)
            if header[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", header[16:24]) != (1800, 1300):
                raise ValueError(f"{path.name}: oczekiwano PNG 1800 × 1300")
        for folder, images in [("screenshots", files), ("extras", extras)]:
            (gallery / folder).mkdir()
            for name in images:
                (gallery / name).rename(gallery / folder / name)
        gallery.rename(output)
    print(f"Zapisano {len(files) + len(extras)} zrzutów w {output}. Przed publikacją obejrzyj każdy obraz.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=ROOT / "Artifacts/ReleaseDerivedData/Build/Products/Release/NetUnstick.app")
    parser.add_argument("--output", type=Path, required=True, help="Nowy katalog na pliki PNG")
    args = parser.parse_args()
    capture(args.app.resolve(), args.output.resolve())
