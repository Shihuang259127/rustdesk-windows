"""Choose a stable upstream release and refuse repeat builds of failed versions."""
import json
import os
import re
import subprocess


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", path], text=True, encoding="utf8"))


def select(upstream, custom):
    version = upstream["tag_name"]
    old = re.fullmatch(r"v(\d+\.\d+\.\d+)-win\.\d+", custom["tag_name"])
    if not old or not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("Unexpected tag format")
    if upstream["draft"] or upstream["prerelease"]:
        raise ValueError("Stable release required")
    newer = tuple(map(int, version.split("."))) > tuple(map(int, old[1].split(".")))
    return version, newer


def main():
    repo = os.environ["GITHUB_REPOSITORY"]
    if repo != "Shihuang259127/rustdesk-windows" or api(f"repos/{repo}")["visibility"] != "public":
        raise RuntimeError("Public target required")
    official = "repos/rustdesk/rustdesk"
    release = api(f"{official}/releases/latest")
    custom = api(f"repos/{repo}/releases/latest")
    version, newer = select(release, custom)
    print(f"Official {version}, custom {custom['tag_name']}, newer={newer}")
    manual = os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch"
    if newer and not manual:
        runs = api(f"repos/{repo}/actions/workflows/private-windows.yml/runs?status=failure&per_page=5")
        for run in runs["workflow_runs"]:
            jobs = api(f"repos/{repo}/actions/runs/{run['id']}/jobs")
            if any(j["name"] == f"Prepare {version}" for j in jobs["jobs"]):
                print("Previous attempt failed. Fix the error and run manually.")
                return
    if not newer and not manual:
        return
    sha = api(f"{official}/commits/{version}")["sha"]
    if not re.fullmatch("[a-f0-9]{40}", sha):
        raise ValueError("Bad commit")
    asset = next(a for a in release["assets"] if a["name"] == f"rustdesk-{version}-x86_64.msi")
    digest = asset["digest"]
    if not re.fullmatch("sha256:[0-9a-f]{64}", digest):
        raise ValueError("Missing MSI checksum")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf8") as out:
        print(f"version={version}\nsha={sha}\nmsi={digest[7:]}", file=out)
        print(f"build={str(newer).lower()}", file=out)


if __name__ == "__main__":
    main()
