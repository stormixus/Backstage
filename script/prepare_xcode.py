"""Prepare a Developer ID archive without uploading or changing the input app."""
import argparse
import datetime
from pathlib import Path
import plistlib
import re
import subprocess
import release


def prepare(app, target, previous):
    release.verify(app, "signed", previous)
    details = release.run("codesign", "-dvvv", app)
    identity = re.search(r"^Authority=(Developer ID Application:.+)$", details, re.M)[1]
    team = re.search(r"^TeamIdentifier=([A-Z0-9]+)$", details, re.M)[1]
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    props = {k: info[k] for k in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")}
    archs = release.run("lipo", "-archs", app / "Contents/MacOS/Backstage").split()
    props.update(ApplicationPath="Applications/Backstage.app", Architectures=archs,
                 SigningIdentity=identity, Team=team)
    target.mkdir(parents=True, exist_ok=False)
    archive = target / "Backstage.xcarchive"
    copy = archive / "Products/Applications/Backstage.app"
    release.run("ditto", app, copy)
    release.run("codesign", "--verify", "--strict", "--deep", copy)
    created = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    (archive / "Info.plist").write_bytes(plistlib.dumps(dict(
        ArchiveVersion=2, CreationDate=created, Name="Backstage",
        SchemeName="Backstage", ApplicationProperties=props)))
    (target / "ExportOptions.plist").write_bytes(plistlib.dumps(dict(
        method="developer-id", destination="upload", teamID=team,
        signingStyle="manual", signingCertificate=identity, manageAppVersionAndBuildNumber=False)))
    print(archive)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--previous", type=int, required=True)
    args = parser.parse_args()
    try:
        prepare(args.app, args.target, args.previous)
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.output)
    except (ValueError, KeyError, OSError) as error:
        raise SystemExit(str(error))
