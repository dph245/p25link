"""Run from the P25Link instance directory. No radio or service control."""
import argparse
import configparser
import datetime as dt
import fcntl
import ipaddress
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

URL = "https://www.pistar.uk/downloads/P25_Hosts.txt"
MARK = "# P25Link managed v1"
TARGET = Path("hosts.txt")
LOCAL = Path("hosts.local.txt")
BLOCK = Path("hosts.blacklist.txt")


def fetch():
    return subprocess.check_output([
        "curl", "-q", "--proto", "=https", "--fail", "--silent", "--show-error",
        "--connect-timeout", "10", "--max-time", "40", "--max-filesize", "262144",
        "--user-agent", "P25Link-Quantar/2.40 (amateur radio hostfile check)", URL
    ]).decode("utf-8")


def number(text, low, high):
    if not re.fullmatch(r"[0-9]{1,6}", text) or not low <= int(text) <= high:
        raise ValueError(f"invalid numeric field {text!r}")
    return int(text)


def row(fields, remote=False):
    key, mode, host, port, scan = fields
    tg = number(key, 11 if remote else 1, 65534 if remote else 999999)
    if tg == 65535 or mode not in ("MMDVM", "P25NX", "P25Link"):
        raise ValueError(f"invalid TG or mode at {key}")
    try:
        addr = ipaddress.ip_address(host)
    except ValueError:
        if len(host) > 253 or not all(re.fullmatch(
                r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?", label)
                for label in host.split(".")):
            raise ValueError(f"invalid hostname at {key}")
        if remote and ("." not in host or host.split(".")[-1].isdigit()):
            raise ValueError(f"invalid public hostname at {key}")
    else:
        if remote and (not addr.is_global or addr.is_multicast):
            raise ValueError(f"non-public address at {key}")
    return tg, (mode, host, number(port, 1, 65535), number(scan, 0, 65535))


def source(text):
    rows, header = {}, []
    if len(text) > 262144:
        raise ValueError("oversized feed")
    for line in text.splitlines():
        if line.startswith("#"):
            header.append(line)
        elif line.strip():
            key, host, port = line.split("\t")
            tg, item = row([key, "MMDVM", host, port, "0"], True)
            if tg in rows:
                raise ValueError(f"duplicate TG {tg}")
            rows[tg] = item
    if not 300 <= len(rows) <= 3000 or not any("dvref.com/aup" in h for h in header):
        raise ValueError("unexpected Pi-Star size or missing attribution")
    stamp, = [h for h in header if h.startswith("# Generated: ")]
    when = dt.datetime.strptime(stamp, "# Generated: %Y-%m-%d %H:%M:%S UTC")
    age = dt.datetime.now(dt.timezone.utc).replace(tzinfo=None) - when
    if not -3600 <= age.total_seconds() <= 7*86400:
        raise ValueError("stale Pi-Star data or incorrect system clock")
    return rows, header


def format_row(tg, item):
    return "\t".join(map(str, (tg, *item)))


def lines(text):
    for line in text.splitlines():
        data = line.partition("#")[0].strip()
        if data:
            yield data.split()


def migrate(old, reference, priority, remote):
    # Compare against a known distribution file. Never infer that a custom
    # endpoint is upstream just because its TG is also in the public feed.
    def parse(text):
        records = {}
        for fields in lines(text):
            if fields == ["pa"]:  # stray line in the 2.40-8 DEB
                continue
            if len(fields) == 3:
                fields = [fields[0], "MMDVM", *fields[1:], "0"]
            if len(fields) == 4 and fields[1].startswith("MMDVM"):
                fields[1:2] = ["MMDVM", fields[1][5:]]
            fields[1] = {"p25Link": "P25Link", "MDVM": "MMDVM"}.get(fields[1], fields[1])
            tg, item = row(fields)
            if tg in records and records[tg] != item:
                raise ValueError(f"conflicting legacy TG {tg}")
            records[tg] = item
        return records

    base, current = parse(reference), parse(old)
    local = ["# TG Mode Host Port Scan. Prefix with fallback to prefer Pi-Star."]
    for tg, item in sorted(current.items()):
        if item[0] != "MMDVM" or item[3] or tg == priority or base.get(tg) != item:
            local.append(format_row(tg, item))
        elif tg not in remote:
            local.append("fallback\t" + format_row(tg, item))
    blocked = ["# One blocked TG per line. Priority TG must remain available."]
    blocked.extend(str(tg) for tg in sorted(base.keys() - current.keys()))
    return "\n".join(local)+"\n", "\n".join(blocked)+"\n"


def merge(remote, local, blacklist, priority):
    result = remote.copy()
    seen = set()
    for fields in lines(local):
        fallback = fields[0] == "fallback"
        tg, item = row(fields[1:] if fallback else fields)
        if tg in seen:
            raise ValueError(f"duplicate local TG {tg}")
        seen.add(tg)
        if not fallback or tg not in remote:
            result[tg] = item
    for (field,) in lines(blacklist):
        result.pop(number(field, 1, 999999), None)
    if priority > 10 and priority not in result:
        raise ValueError("priority TG missing or blocked")
    return result


def atomic(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        name = Path(tmp.name)
        try:
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
            tmp.close()
            os.replace(name, path)
        finally:
            name.unlink(missing_ok=True)
    fd = os.open(path.parent, os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def update(text, priority, reference=None, dry=False):
    remote, header = source(text)
    original = TARGET.read_bytes()
    old = original.decode()
    if reference is not None:
        if old.startswith(MARK) or LOCAL.exists() or BLOCK.exists():
            raise ValueError("migration would overwrite existing settings")
        local, blacklist = migrate(old, reference, priority, remote)
    else:
        if not old.startswith(MARK+"\n"):
            raise ValueError("unmanaged hosts.txt; explicit migration required")
        local, blacklist = LOCAL.read_text(), BLOCK.read_text()
        match = re.search(r"^# Pi-Star records: (\d+)$", old, re.M)
        if not match or len(remote) < int(match[1]) * 0.8:
            raise ValueError("unexpected feed shrinkage")
    result = merge(remote, local, blacklist, priority)
    body = [format_row(tg, item) for tg, item in sorted(result.items())]
    data = "\n".join([MARK, f"# Pi-Star records: {len(remote)}", *header, *body, ""])
    print(f"Pi-Star={len(remote)} merged={len(result)} priority={priority}")
    # Timestamp-only changes must not cause daily rewrites and reloads.
    def stable(value):
        return [s for s in value.splitlines() if not s.startswith("# Generated: ")]
    if stable(old) == stable(data):
        print("unchanged")
        return
    if dry:
        print("preview only")
        return
    if TARGET.read_bytes() != original:
        raise ValueError("hosts.txt changed during update")
    atomic(Path("hosts.txt.previous"), original)
    if reference is not None:
        atomic(LOCAL, local.encode())
        atomic(BLOCK, blacklist.encode())
    atomic(TARGET, data.encode())
    print("published")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--init-from", type=Path, help="unmodified distribution hosts.txt")
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args()
    cfg = configparser.ConfigParser(interpolation=None, strict=False)
    cfg.read("config.ini")
    if Path(cfg["TalkGroups"]["HostsFile"]).resolve() != TARGET.resolve():
        raise ValueError("wrong instance directory")
    priority = number(cfg["Settings"]["PriorityTG"], 1, 65535)
    with open(".hosts.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        update(fetch(), priority, args.init_from.read_text() if args.init_from else None, args.preview)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, configparser.Error, subprocess.CalledProcessError) as exc:
        sys.exit(f"Host update failed: {exc}")
