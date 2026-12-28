"""Build source-only (default) or private local archives from explicit paths."""
import argparse
import os
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBLIC = {
    "模型-Models/60Hz/dot": {".mjs", ".md", ".py"},
    "docs": {".md"}, "tools": {".py"}, "launcher": {".cs", ".mjs"},
    "launcher/flash": {".as", ".py"}, "60Hz/src": {".as", ".mjs", ".py", ".cs"},
    "60Hz/shared": {".as"}, "60Hz/tests": {".mjs", ".py", ".json", ".md", ".gz"},
}
for generation in ("初代-Original", "一代-Gen1"):
    PUBLIC["60Hz/" + generation] = {".mjs"}
    for hz in ("25Hz", "60Hz"):
        PUBLIC[f"模型-Models/{hz}/{generation}"] = {".as", ".md"}

def collect(local):
    files = {"README.md", "THIRD_PARTY.md", ".gitignore", "模型-Models/README.md", "60Hz/README.md"}
    for folder, extensions in PUBLIC.items():
        for p in (ROOT / folder).iterdir():
            if p.is_file() and p.suffix in extensions:
                files.add(p.relative_to(ROOT).as_posix())
    for hz in ("25Hz", "60Hz"):
        for gen in ("初代-Original", "一代-Gen1"):
            files.add(f"模型-Models/{hz}/{gen}/controller.as")
        for module in ("planning", "position", "laser", "duel"):
            files.add(f"模型-Models/{hz}/一代-Gen1/{module}.as")
    files.update(("60Hz/tests/compare.mjs", "60Hz/src/compile_worker.py",
                  "launcher/flash/build_movie.py", "tools/package.py"))
    if local:
        files.update(("坦克动荡-TankTrouble-25Hz.exe", "坦克动荡-TankTrouble-60Hz.exe", "游戏-Game/TankTroublev40.swf",
                      "游戏-Game/TankTroubleAI.swf", "60Hz/Battle60.swf",
                      "Ruffle/ruffle.exe", "Ruffle/LICENSE.md", "Ruffle/README.md",
                      "模型-Models/25Hz/Rust Bot/_engine_4399.py", "模型-Models/60Hz/Rust Bot/rust60.py",
                      "模型-Models/共享-Shared/Hybrid/policy.mjs", "模型-Models/共享-Shared/Hybrid/encoder.wasm",
                      "模型-Models/共享-Shared/Hybrid/LICENSE", "模型-Models/共享-Shared/Hybrid/parity.json"))
        for gen in ("初代-Original", "一代-Gen1"):
            files.add(f"模型-Models/60Hz/{gen}/brain.mjs")
            for hz in ("25Hz", "60Hz"):
                files.add(f"模型-Models/{hz}/{gen}/controller.avm1")
        for folder in ("游戏-Game", "60Hz"):
            for asset in ("Crate", "GameTank", "Laika", "Tank"):
                files.add(f"{folder}/Assets/{asset}.swf")
        for name in ("Hybrid", "Hybrid Night2"):
            for ext in ("bin", "json"):
                files.add(f"模型-Models/共享-Shared/{name}/hybrid.{ext}")
        for p in (ROOT / "模型-Models/共享-Shared/Hybrid/encoder-src").rglob("*"):
            if p.is_file() and (p.suffix == ".rs" or p.name in ("Cargo.toml", "Cargo.lock")):
                files.add(p.relative_to(ROOT).as_posix())
    if local:
        files = {key for key in files if not key.startswith('60Hz/tests/')}
    for key in files:
        source = ROOT / key
        if not source.is_file() or ROOT not in source.resolve().parents:
            raise FileNotFoundError(key)
    return sorted(files)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true", help="include local game and third-party runtime")
    args = parser.parse_args()
    folder = "坦克动荡-TankTrouble" if args.local else "坦克动荡-TankTrouble-GitHub"
    files = collect(args.local)
    target = ROOT / "dist" / (folder + ".zip")
    target.parent.mkdir(exist_ok=True)
    tmp = target.with_suffix(".zip.tmp")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for key in files:
            z.write(ROOT / key, folder + "/" + key)
    with zipfile.ZipFile(tmp) as z:
        if len(z.namelist()) != len(files) or z.testzip() is not None:
            raise ValueError("Archive validation failed")
    os.replace(tmp, target)
    print(target, len(files), "files")

if __name__ == "__main__":
    main()

