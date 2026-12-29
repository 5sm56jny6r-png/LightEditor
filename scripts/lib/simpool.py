#!/usr/bin/env python3
"""The machine-wide simulator pool every LightEditor script uses.

Several agents (each in its own git worktree) run tests on one Mac at once. Each
booted iOS simulator is a few hundred processes, so a fixed number of simulators,
shared by every run on the machine, keeps the Mac usable:

  - Slots. A run leases slots before it boots anything, and waits its turn (first
    come, first served) while every slot is taken. LIGHTEDITOR_SIM_SLOTS (3) sets
    how many simulators may be booted at once, machine-wide.
  - Reuse. Slot K of device type T is one simulator, "LightEditor UITest T · slot K",
    created once and booted again by each run that leases slot K, so a run neither
    pays for a first boot nor creates and deletes simulators (simctl create and
    delete are what hung when the machine was loaded).
  - Bounded disk. Each slot keeps one simulator per device type it has run, and each
    holds about 3 GB once booted (the app, system assets, the tests' files) and grows
    run after run; 11 of them once filled the disk. So when a run releases its slots,
    the copies of the fixture library its UI tests left in the test runner's tmp
    folder are deleted, a simulator still holding more than LIGHTEDITOR_SIM_MAX_GB (5)
    is erased, and only the LIGHTEDITOR_SIM_KEEP (6) most recently used pool
    simulators are kept: older idle ones are deleted, then and by the sweep each run
    starts with.
  - No leaks. A run's simulators are shut down when it releases its slots, and a
    guard process, detached from the run's process group, shuts them down if the run
    dies without releasing (killed, timed out, its terminal closed). Every run also
    sweeps first: slots whose owner is gone are freed, pool simulators booted
    without a lease are shut down, simulators from the old per-run scheme are
    deleted, and so are the work folders of runs that are gone.
  - Timeouts. Every simctl call has one, since CoreSimulator stops answering under
    load.

State lives in /private/tmp/LightEditorSimPool (state.json, under a file lock).

  simpool.py acquire --owner PID --want N [--min M] [--label TEXT]   prints the slots
  simpool.py guard --owner PID          watches PID; when it exits, releases its slots
  simpool.py release --owner PID        frees PID's slots and shuts down their simulators
  simpool.py device TYPE SLOT           prints the UDID of slot SLOT's TYPE simulator
  simpool.py boot UDID                  boots it and waits until it's ready
  simpool.py shutdown UDID...           shuts them down
  simpool.py lock NAME --owner PID      a machine-wide mutex (e.g. the Mac's mouse)
  simpool.py unlock NAME --owner PID
  simpool.py sweep                      the cleanup every run does first
  simpool.py status                     who holds what, and what's booted
  simpool.py clean                      sweep, then delete every idle pool simulator
  simpool.py trim                       erase oversized idle pool simulators, delete the
                                        least recently used ones beyond the cap
"""

import fcntl
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
from contextlib import contextmanager

ROOT = os.environ.get("LIGHTEDITOR_SIM_POOL_DIR", "/private/tmp/LightEditorSimPool")
STATE = os.path.join(ROOT, "state.json")
LOCK = os.path.join(ROOT, "lock")
PREFIX = "LightEditor UITest "
POOL_NAME = re.compile(r"^LightEditor UITest (?P<type>.+) · slot (?P<slot>\d+)$")
# A lease older than this belongs to a run that's stuck: a whole UI run takes ~20 min.
LEASE_LIMIT = int(os.environ.get("LIGHTEDITOR_SIM_LEASE_LIMIT", 3 * 3600))
# Simulators from the old scheme (one per run, deleted afterwards) left behind by a run
# that died. Only ones this old are deleted: a younger one may belong to a live run of
# an older checkout's script.
LEGACY_AGE = 3 * 3600
# A pool simulator holding more data than this is erased when its slot is released. A
# freshly booted one with the app installed holds about 3 GB.
MAX_DATA_BYTES = float(os.environ.get("LIGHTEDITOR_SIM_MAX_GB", 5)) * 1e9
# Pool simulators kept between runs, across slots and device types.
KEEP = max(1, int(os.environ.get("LIGHTEDITOR_SIM_KEEP", 6)))
# The UI tests copy the fixture library into their runner's tmp folder, about 85 MB a
# test, and never delete it; it goes when the run's slots are released.
RUNNER = "com.chriskonstad.lighteditor.uitests.xctrunner"


def slot_count():
    return max(1, int(os.environ.get("LIGHTEDITOR_SIM_SLOTS", "3")))


def log(message):
    print(message, file=sys.stderr, flush=True)


# --- processes ---

def start_time(pid):
    """The process's start time, to tell it from a later process given the same PID."""
    try:
        out = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, text=True, timeout=10)
        return out.stdout.strip()
    except subprocess.TimeoutExpired:
        return ""


def alive(holder):
    pid = holder.get("owner")
    if not pid:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    started = start_time(pid)
    return bool(started) and started == holder.get("start")


def describe(holder):
    age = int(time.time() - holder.get("since", time.time()))
    where = os.path.basename(holder.get("cwd", "")) or "?"
    return f"{holder.get('label', '?')} (pid {holder.get('owner')}, {where}, {age // 60} min)"


# --- state ---

@contextmanager
def locked_state():
    os.makedirs(ROOT, exist_ok=True)
    with open(LOCK, "a+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(STATE) as f:
                state = json.load(f)
        except (FileNotFoundError, json.JSONDecodeError):
            state = {}
        state.setdefault("slots", {})
        state.setdefault("queue", [])
        state.setdefault("locks", {})
        state.setdefault("next_ticket", 1)
        yield state
        tmp = STATE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(state, f, indent=1)
        os.replace(tmp, STATE)


def stale(holder):
    """A slot's holder that's gone, or stuck: a whole UI run takes ~20 min."""
    if not alive(holder):
        return True
    return not holder.get("reclaiming") and time.time() - holder.get("since", time.time()) > LEASE_LIMIT


def reap(state):
    """Drops queue places and locks whose owner is gone, and returns the slots whose
    holder is stale. Those stay taken until `reclaim` has shut their simulators down,
    so no other run boots one meanwhile."""
    stale_slots = [int(k) for k, holder in state["slots"].items() if stale(holder)]
    state["queue"] = [w for w in state["queue"] if alive(w)]
    for name, holder in list(state["locks"].items()):
        if not alive(holder):
            del state["locks"][name]
    return stale_slots


def reclaim(slots, note=""):
    """Takes the slots over, so no run can boot their simulators, shuts those down,
    then frees the slots. Takes only a slot that's free, stale, or handed over by
    `release`; one a live run leased meanwhile is left alone."""
    if not slots:
        return
    me = holder_for(os.getpid(), "simpool cleanup")
    me["reclaiming"] = True
    with locked_state() as state:
        taken = []
        for k in slots:
            holder = state["slots"].get(str(k))
            if holder is None or holder.get("release_by") == os.getpid() or stale(holder):
                if holder and note:
                    log(f"simpool: {note} slot {k}: {describe(holder)}")
                state["slots"][str(k)] = me
                taken.append(k)
    try:
        shutdown_slots(taken)
        erase_oversized(taken)
    finally:
        with locked_state() as state:
            for k in taken:
                if state["slots"].get(str(k), {}).get("owner") == os.getpid():
                    del state["slots"][str(k)]


def clear_test_files(data_path):
    """Empties the UI test runner's tmp folder in a shut-down simulator's data."""
    apps = os.path.join(data_path, "Containers", "Data", "Application")
    try:
        containers = os.listdir(apps)
    except OSError:
        return
    for container in containers:
        try:
            with open(os.path.join(apps, container, ".com.apple.mobile_container_manager.metadata.plist"), "rb") as f:
                if plistlib.load(f).get("MCMMetadataIdentifier") != RUNNER:
                    continue
        except (OSError, plistlib.InvalidFileException):
            continue
        tmp = os.path.join(apps, container, "tmp")
        for name in os.listdir(tmp) if os.path.isdir(tmp) else []:
            path = os.path.join(tmp, name)
            if os.path.isdir(path) and not os.path.islink(path):
                shutil.rmtree(path, ignore_errors=True)
            else:
                try:
                    os.remove(path)
                except OSError:
                    pass


def data_size(path):
    try:
        out = subprocess.run(["du", "-sk", path], capture_output=True, text=True, timeout=120).stdout
        return int(out.split()[0]) * 1024
    except (subprocess.TimeoutExpired, ValueError, IndexError):
        return 0


def erase_oversized(slots):
    """Clears the test files from the slots' shut-down simulators, and erases those
    that still hold more than MAX_DATA_BYTES. Only for slots this process holds, so
    nothing boots them meanwhile."""
    wanted = {str(s) for s in slots}
    for d in pool_devices():
        if d["slot"] not in wanted or d["state"] != "Shutdown" or not d["path"]:
            continue
        clear_test_files(d["path"])
        if d["size"] > MAX_DATA_BYTES and (size := data_size(d["path"])) > MAX_DATA_BYTES:
            log(f"simpool: erasing {d['name']}, which grew to {size / 1e9:.1f} GB")
            try:
                simctl("erase", d["udid"], timeout=300, check=False)
            except SystemExit as e:
                log(str(e))


def trim():
    """Keeps the KEEP most recently used pool simulators: deletes older ones whose slot
    nobody holds (taking those slots over meanwhile), and erases oversized idle ones."""
    pool = pool_devices()
    if len(pool) <= KEEP and all(d["size"] <= MAX_DATA_BYTES for d in pool):
        return
    me = holder_for(os.getpid(), "simpool trim")
    me["reclaiming"] = True
    with locked_state() as state:
        free = {str(k) for k in range(1, 100)} - set(state["slots"])
        for k in free:
            state["slots"][k] = me
    try:
        pool = pool_devices()
        newest_first = sorted(pool, key=lambda d: d["last_used"] or "", reverse=True)
        doomed = [d for d in newest_first[KEEP:] if d["slot"] in free and d["state"] == "Shutdown"]
        if doomed:
            log(f"simpool: deleting {len(doomed)} least recently used pool simulator(s), keeping {KEEP} (LIGHTEDITOR_SIM_KEEP)")
            try:
                simctl("delete", *[d["udid"] for d in doomed], timeout=300, check=False)
            except SystemExit as e:
                log(str(e))
        erase_oversized(int(k) for k in free)
    finally:
        with locked_state() as state:
            for k in free:
                if state["slots"].get(k, {}).get("owner") == os.getpid():
                    del state["slots"][k]


def holder_for(owner, label):
    return {"owner": owner, "start": start_time(owner), "label": label, "cwd": os.getcwd(), "since": time.time()}


# --- simctl ---

def simctl(*args, timeout=120, check=True):
    """Runs `xcrun simctl`, giving up after `timeout` seconds instead of hanging."""
    try:
        result = subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"simpool: `simctl {' '.join(args)}` didn't answer in {timeout} s (CoreSimulator is overloaded or stuck)")
    if check and result.returncode != 0:
        raise SystemExit(f"simpool: `simctl {' '.join(args)}` failed: {result.stderr.strip()}")
    return result


def devices():
    """Every simulator, as (udid, name, state, runtime identifier, data path)."""
    listing = json.loads(simctl("list", "devices", "-j", timeout=60).stdout)
    for runtime, entries in listing["devices"].items():
        for d in entries:
            yield d["udid"], d["name"], d["state"], runtime, d.get("dataPath", "")


def pool_devices():
    """The pool's simulators, as dicts: udid, name, state, slot, last_used, size."""
    listing = json.loads(simctl("list", "devices", "-j", timeout=60).stdout)
    pool = []
    for entries in listing["devices"].values():
        for d in entries:
            if m := POOL_NAME.match(d["name"]):
                pool.append({"udid": d["udid"], "name": d["name"], "state": d["state"], "slot": m["slot"],
                             "last_used": d.get("lastUsedAt", ""), "size": d.get("dataPathSize", 0),
                             "path": d.get("dataPath", "")})
    return pool


def newest_runtime(device_type):
    runtimes = json.loads(simctl("list", "runtimes", "-j", timeout=60).stdout)["runtimes"]
    fitting = [r for r in runtimes
               if r["platform"] == "iOS" and r["isAvailable"]
               and any(t["name"] == device_type for t in r.get("supportedDeviceTypes", []))]
    if not fitting:
        raise SystemExit(f'simpool: no iOS runtime supports "{device_type}"')
    return max(fitting, key=lambda r: [int(p) for p in r["version"].split(".")])["identifier"]


def shutdown(udids):
    for udid in udids:
        # "Unable to shutdown device in current state: Shutdown" is fine.
        try:
            simctl("shutdown", udid, timeout=90, check=False)
        except SystemExit as e:
            log(str(e))


def shutdown_slots(slots):
    if not slots:
        return
    wanted = {str(s) for s in slots}
    booted = [udid for udid, name, state, _, _ in devices()
              if state != "Shutdown" and (m := POOL_NAME.match(name)) and m["slot"] in wanted]
    shutdown(booted)


# --- commands ---

def cmd_acquire(args):
    owner, want, minimum, label = args.owner, args.want, args.min, args.label
    total = slot_count()
    want = max(1, min(want, total))
    minimum = max(1, min(minimum, want))
    with locked_state() as state:
        stale = reap(state)
        ticket = state["next_ticket"]
        state["next_ticket"] += 1
        state["queue"].append({**holder_for(owner, label), "ticket": ticket})
    reclaim(stale, "freeing, from a run that ended without releasing it,")
    last_note = 0.0
    while True:
        with locked_state() as state:
            stale = reap(state)
            granted = []
            head = state["queue"][0] if state["queue"] else None
            if head and head["ticket"] == ticket:
                free = [k for k in range(1, total + 1) if str(k) not in state["slots"]]
                if len(free) >= minimum:
                    granted = free[:want]
                    for k in granted:
                        state["slots"][str(k)] = holder_for(owner, label)
                    state["queue"].pop(0)
            elif not any(w["ticket"] == ticket for w in state["queue"]):
                raise SystemExit("simpool: this run's place in the queue was lost (owner gone?)")
            holders = [describe(h) for h in state["slots"].values()]
            waiting = len([w for w in state["queue"] if w["ticket"] < ticket])
        reclaim(stale, "freeing, from a run that ended without releasing it,")
        if granted:
            print(" ".join(str(k) for k in granted))
            return
        if time.time() - last_note > 60:
            ahead = f", {waiting} run(s) ahead in the queue" if waiting else ""
            log(f"Waiting for a simulator slot ({total} machine-wide, LIGHTEDITOR_SIM_SLOTS){ahead}. Held by:")
            for h in holders:
                log(f"  {h}")
            last_note = time.time()
        time.sleep(2)


def release(owner):
    with locked_state() as state:
        stale = reap(state)
        mine = [int(k) for k, h in state["slots"].items() if h.get("owner") == owner]
        for k in mine:
            # reclaim takes these over even though the owner may still be running.
            state["slots"][str(k)]["release_by"] = os.getpid()
        state["queue"] = [w for w in state["queue"] if w.get("owner") != owner]
        for name, holder in list(state["locks"].items()):
            if holder.get("owner") == owner:
                del state["locks"][name]
    reclaim(mine)
    reclaim(stale, "freeing, from a run that ended without releasing it,")
    trim()


def cmd_release(args):
    release(args.owner)


def cmd_guard(args):
    """Detaches (own session, so killing the run's process group spares it), then waits
    for the owner to exit and releases whatever it still holds."""
    owner = args.owner
    if os.fork():
        return
    os.setsid()
    if os.fork():
        os._exit(0)
    devnull = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(devnull, fd)
    started = start_time(owner)
    while True:
        try:
            os.kill(owner, 0)
            if start_time(owner) != started:
                break
        except ProcessLookupError:
            break
        except PermissionError:
            pass
        time.sleep(3)
    try:
        release(owner)
    finally:
        os._exit(0)


def cmd_device(args):
    device_type, slot = args.type, args.slot
    name = f"{PREFIX}{device_type} · slot {slot}"
    runtime = newest_runtime(device_type)
    found = [(udid, rt) for udid, n, _, rt, _ in devices() if n == name]
    for udid, rt in found:
        if rt == runtime:
            print(udid)
            return
    # An older runtime (Xcode was updated), or a duplicate: replace it.
    for udid, _ in found:
        simctl("shutdown", udid, timeout=90, check=False)
        simctl("delete", udid, timeout=120, check=False)
    print(simctl("create", name, device_type, runtime, timeout=180).stdout.strip())


def cmd_boot(args):
    result = simctl("boot", args.udid, timeout=180, check=False)
    if result.returncode != 0 and "current state: Booted" not in result.stderr:
        raise SystemExit(f"simpool: couldn't boot {args.udid}: {result.stderr.strip()}")
    simctl("bootstatus", args.udid, timeout=300)


def cmd_shutdown(args):
    shutdown(args.udids)


def cmd_lock(args):
    """A machine-wide mutex, for things only one run may use at a time (the Mac's mouse
    and keyboard for the Mac UI tests). Waits for it; released with unlock or when the
    owner exits (the guard, or the next caller's reap)."""
    last_note = 0.0
    while True:
        with locked_state() as state:
            reap(state)
            holder = state["locks"].get(args.name)
            if holder is None:
                state["locks"][args.name] = holder_for(args.owner, args.label)
                return
            held_by = describe(holder)
        if time.time() - last_note > 60:
            log(f"Waiting for {args.name}, held by {held_by}")
            last_note = time.time()
        time.sleep(2)


def cmd_unlock(args):
    with locked_state() as state:
        holder = state["locks"].get(args.name)
        if holder and holder.get("owner") == args.owner:
            del state["locks"][args.name]


def sweep(delete_idle=False):
    with locked_state() as state:
        stale = reap(state)
    reclaim(stale, "freeing, from a run that ended without releasing it,")
    with locked_state() as state:
        leased = set(state["slots"])
    now = time.time()
    stray, legacy, idle = set(), [], []
    for udid, name, state_, _, path in devices():
        if not name.startswith(PREFIX):
            continue
        m = POOL_NAME.match(name)
        if m:
            if m["slot"] not in leased:
                if state_ != "Shutdown":
                    stray.add(int(m["slot"]))
                idle.append(udid)
            continue
        try:
            born = os.stat(os.path.dirname(path) if path else "").st_birthtime
        except OSError:
            born = now
        if now - born > LEGACY_AGE:
            legacy.append(udid)
    if stray:
        log(f"simpool: shutting down pool simulators booted without a lease (slots {sorted(stray)})")
        reclaim(sorted(stray))
    if legacy:
        log(f"simpool: deleting {len(legacy)} simulator(s) left by old-style runs")
        shutdown(legacy)
        simctl("delete", *legacy, timeout=300, check=False)
    if delete_idle and idle:
        # Only slots nobody holds; take them over first so no run boots one meanwhile.
        me = holder_for(os.getpid(), "simpool clean")
        me["reclaiming"] = True
        with locked_state() as state:
            free = {str(k) for k in range(1, 100)} - set(state["slots"])
            for k in free:
                state["slots"][k] = me
        try:
            idle = [udid for udid, name, _, _, _ in devices() if (m := POOL_NAME.match(name)) and m["slot"] in free]
            if idle:
                log(f"simpool: deleting {len(idle)} idle pool simulator(s)")
                shutdown(idle)
                simctl("delete", *idle, timeout=300, check=False)
        finally:
            with locked_state() as state:
                for k in free:
                    if state["slots"].get(k, {}).get("owner") == os.getpid():
                        del state["slots"][k]


def sweep_work_folders():
    """The per-run folders the scripts make in /private/tmp (LightEditorUITests-<kind>-<pid>)
    for a run that was killed before its exit trap ran."""
    import glob
    import shutil
    for folder in glob.glob("/private/tmp/LightEditorUITests-*-*"):
        pid = folder.rsplit("-", 1)[-1]
        if not pid.isdigit():
            continue
        try:
            os.kill(int(pid), 0)
            continue
        except ProcessLookupError:
            shutil.rmtree(folder, ignore_errors=True)
        except PermissionError:
            continue


def cmd_sweep(args):
    sweep()
    trim()
    sweep_work_folders()


def cmd_trim(args):
    trim()


def cmd_clean(args):
    sweep(delete_idle=True)
    sweep_work_folders()


def cmd_status(args):
    with locked_state() as state:
        stale = reap(state)
    reclaim(stale, "freeing, from a run that ended without releasing it,")
    with locked_state() as state:
        slots = dict(state["slots"])
        queue = list(state["queue"])
        locks = dict(state["locks"])
    total = slot_count()
    print(f"Simulator slots: {len(slots)} of {total} leased (LIGHTEDITOR_SIM_SLOTS)")
    for k in sorted(slots, key=int):
        print(f"  slot {k}: {describe(slots[k])}")
    for w in queue:
        print(f"  waiting: {describe(w)}")
    for name, holder in locks.items():
        print(f"Lock {name}: {describe(holder)}")
    booted = [(name, udid) for udid, name, s, _, _ in devices() if s != "Shutdown"]
    ours = [b for b in booted if b[0].startswith(PREFIX)]
    others = [b for b in booted if not b[0].startswith(PREFIX)]
    pool = pool_devices()
    print(f"Pool simulators: {len(pool)} (keeps {KEEP}, LIGHTEDITOR_SIM_KEEP), {sum(d['size'] for d in pool) / 1e9:.1f} GB")
    print(f"Booted LightEditor test simulators: {len(ours)}")
    for name, udid in ours:
        print(f"  {name} ({udid})")
    if others:
        print(f"Other booted simulators (yours, left alone): {len(others)}")
        for name, udid in others:
            print(f"  {name} ({udid})")


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("acquire")
    p.add_argument("--owner", type=int, required=True)
    p.add_argument("--want", type=int, default=1)
    p.add_argument("--min", type=int, default=1)
    p.add_argument("--label", default="a test run")
    p.set_defaults(func=cmd_acquire)
    for name, func in [("release", cmd_release), ("guard", cmd_guard)]:
        p = sub.add_parser(name)
        p.add_argument("--owner", type=int, required=True)
        p.set_defaults(func=func)
    p = sub.add_parser("device")
    p.add_argument("type")
    p.add_argument("slot", type=int)
    p.set_defaults(func=cmd_device)
    p = sub.add_parser("boot")
    p.add_argument("udid")
    p.set_defaults(func=cmd_boot)
    p = sub.add_parser("shutdown")
    p.add_argument("udids", nargs="*")
    p.set_defaults(func=cmd_shutdown)
    p = sub.add_parser("lock")
    p.add_argument("name")
    p.add_argument("--owner", type=int, required=True)
    p.add_argument("--label", default="a test run")
    p.set_defaults(func=cmd_lock)
    p = sub.add_parser("unlock")
    p.add_argument("name")
    p.add_argument("--owner", type=int, required=True)
    p.set_defaults(func=cmd_unlock)
    for name, func in [("sweep", cmd_sweep), ("status", cmd_status), ("clean", cmd_clean), ("trim", cmd_trim)]:
        sub.add_parser(name).set_defaults(func=func)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
