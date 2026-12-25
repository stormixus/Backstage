#!/usr/bin/env python3
"""Validate a staged .app or make a, round-trip tested archive."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
from urllib.parse import urlsplit

def require(ok, reason):
    if not ok:
        raise ValueError(reason)

def run(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True)

def check_feed(url, key):
    parsed = urlsplit(url)
    host = (parsed.hostname or '').rstrip('.').lower()
    require(url.startswith("https://") and '.' in host and not any(c.isspace() for c in url)
            and parsed.username is None and parsed.password is None and not parsed.fragment
            and not parsed.query and parsed.path not in ("", "/")
            and not host.endswith((".local", ".invalid", ".test", ".example"))
            and not any(host == s or host.endswith("." + s) for s in ("example.com","example.org","example.net")),
            "공개 HTTPS 업데이트 피드 경로가 필요합니다.")
    require(parsed.port is None or 0 < parsed.port <= 65535, "피드 포트를 확인하세요.")
    raw = base64.b64decode(key, validate=True)
    require(len(raw) == 32 and raw != bytes(32), "Sparkle 공개키 형식을 확인하세요.")

def configure(path):
    url = os.environ.get("BACKSTAGE_FEED_URL", "")
    key = os.environ.get("BACKSTAGE_PUBLIC_KEY", "")
    if not url and not key:
        return
    check_feed(url, key)
    info = plistlib.loads(path.read_bytes())
    info.update(SUFeedURL=url, SUPublicEDKey=key, SUEnableAutomaticChecks=False,
                SUAutomaticallyUpdate=False, SURequireSignedFeed=True,
                SURequireFeedBundleIdentifier=True, SUVerifyUpdateBeforeExtraction=True)
    path.write_bytes(plistlib.dumps(info))

def check_binary(bundle, info, identifier, executable, kind):
    require(info.get("CFBundleIdentifier") == identifier and info.get("CFBundleExecutable") == executable
            and info.get("CFBundlePackageType") == kind, "번들 식별자 또는 실행 파일 정보가 다릅니다.")
    binary = bundle / "Contents" / "MacOS" / executable
    require(binary.is_file() and os.access(binary, os.X_OK)
            and binary.resolve() == bundle.resolve() / "Contents" / "MacOS" / executable,
            "내장 실행 파일 누락 또는 잘못된 링크입니다.")
    return binary

def verify(app, mode, previous):
    signed = mode in ("signed", "release")
    contents = app / "Contents"
    plist = contents / "Info.plist"
    run("plutil", "-lint", plist)
    info = plistlib.loads(plist.read_bytes())
    build = info["CFBundleVersion"]
    require(build.isascii() and build.isdigit() and int(build)>previous, "빌드 번호가 이전 버전보다 커야 합니다.")
    binary = check_binary(app, info, "local.backstage.portal", "Backstage", "APPL")
    worker = contents / "XPCServices/local.backstage.portal.inspector.xpc"
    require(worker.is_dir() and (contents / "Frameworks/Sparkle.framework/Sparkle").is_file(), "내장 서비스 또는 프레임워크 누락")
    require(worker.resolve() == app.resolve() / worker.relative_to(app), "XPC 서비스 위치가 다릅니다.")
    worker_info = plistlib.loads((worker/"Contents/Info.plist").read_bytes())
    check_binary(worker, worker_info, "local.backstage.portal.inspector", "BackstageWorker", "XPC!")
    require(worker_info.get("CFBundleVersion") == build and
            worker_info.get("XPCService", {}).get("ServiceType") == "Application", "XPC 빌드 또는 서비스 유형이 다릅니다.")
    require("@rpath/Sparkle.framework/" in run("otool","-L",binary)
            and "@executable_path/../Frameworks" in run("otool","-l",binary), "Sparkle 연결을 확인하세요.")
    run("codesign", "--verify", "--strict", "--deep", app)
    if signed or "SUFeedURL" in info or "SUPublicEDKey" in info:
        check_feed(info.get("SUFeedURL",""), info.get("SUPublicEDKey",""))
    if signed:
        require(all(info.get(k) is True for k in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier",
                                                "SUVerifyUpdateBeforeExtraction")), "Sparkle 검증 옵션을 확인하세요.")
        teams = set()
        framework = contents / "Frameworks/Sparkle.framework"
        nested = framework / "Versions/B"
        for target in [app, worker, framework, nested/"Autoupdate", nested/"Updater.app",
                       nested/"XPCServices/Installer.xpc", nested/"XPCServices/Downloader.xpc"]:
            details = run("codesign","-dvvv",target)
            team = re.search(r"^TeamIdentifier=([A-Z0-9]+)$",details,re.M)
            require(team and "Authority=Developer ID Application:" in details and "runtime" in details and "Timestamp=" in details,
                    "Developer ID와 Hardened Runtime을 확인하세요.")
            teams.add(team[1])
        require(len(teams)==1, "XPC와 앱 서명 팀이 다릅니다.")
    if mode == "release":
        run("xcrun","stapler","validate",app)
        run("spctl","--assess","--type","execute",app)
    return dict(version=info["CFBundleShortVersionString"], build=build,
                minimumOS=info["LSMinimumSystemVersion"], mode=mode)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    parser.add_argument("--mode", choices=["local","signed","release"], default="local")
    parser.add_argument("--previous", type=int, default=0)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--configure", action="store_true")
    args = parser.parse_args()
    if args.configure:
        return configure(args.app)
    meta = verify(args.app,args.mode,args.previous)
    if args.archive:
        out = args.archive
        require(not out.exists() and not out.with_suffix(".json").exists(), "기존 결과를 덮어쓸 수 없습니다.")
        out.parent.mkdir(exist_ok=True, parents=True)
        with tempfile.TemporaryDirectory(dir=out.parent) as temp:
            zipfile = Path(temp)/"archive.zip"
            unpack = Path(temp)/"unpack"
            run("ditto","-c","-k","--keepParent",args.app,zipfile)
            run("ditto","-x","-k",zipfile,unpack)
            require(meta==verify(unpack/args.app.name,args.mode,args.previous), "압축 검증 실패")
            sha = hashlib.sha256()
            with zipfile.open("rb") as f:
                for block in iter(lambda:f.read(1048576), b""):
                    sha.update(block)
            meta.update(size=zipfile.stat().st_size,sha256=sha.hexdigest())
            os.link(zipfile, out)
            with out.with_suffix(".json").open("x") as f:
                json.dump(meta,f,indent=2)
    print(json.dumps(meta))
if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as e:
        raise SystemExit(e.output)
    except (ValueError, KeyError, OSError) as e:
        raise SystemExit(str(e))
