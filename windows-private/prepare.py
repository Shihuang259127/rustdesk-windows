import os
import sys
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
source, overlay = map(Path, sys.argv[1:])
for tree, patch in [(source, "privacy.patch"), (overlay, "mode1.patch")]:
    for args in [["--check"], []]:
        subprocess.run(["git", "apply", *args, str(root / patch)], cwd=tree, check=True)

# Fail before the Windows job if the release or the pinned bridge no longer matches.
version = os.environ["VERSION"]
if ('version = "' + version + '"') not in (source / "Cargo.toml").read_text().split("[dependencies]")[0]:
    raise RuntimeError("Cargo version mismatch")
checks = {
    source / "src/common.rs": ["Check-PrivateUpdate.ps1", "clear_software_update_url();"],
    source / "src/virtual_display_manager.rs": ["is_inactive_amyuni_source", "activate_privacy_monitor"],
    source / "src/privacy_mode.rs": ["slow_display_switch_returns_its_result_instead_of_a_premature_timeout"],
    overlay / "WindowInjection/dllmain.cpp": ["BLACK_BRUSH", "MagShowSystemCursor(FALSE)", "MagShowSystemCursor(TRUE)"],
}
for path, expected in checks.items():
    data = path.read_bytes()
    for marker in expected:
        if marker.encode() not in data:
            raise RuntimeError(f"{path}: missing {marker}")
print(f"Both privacy patches and release notifier applied to {version}")
