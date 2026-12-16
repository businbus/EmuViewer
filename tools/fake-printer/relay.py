#!/usr/bin/env python3
"""Runs the pretend printer in the emulator and collects what apps print.

Each job is saved in build/jobs/. With --printer it is also sent, unchanged, to that Mac print queue.
A job ends when no more data has arrived for a moment, because ESC/POS has no end-of-job mark.
"""
import argparse
import datetime
import os
import pathlib
import select
import subprocess

QUIET_SECONDS = 1.0
SEND_TIMEOUT_SECONDS = 30
JOBS = pathlib.Path(__file__).resolve().parent / "build" / "jobs"


def finish_job(data, queue):
    path = JOBS / f"job-{datetime.datetime.now():%Y%m%d-%H%M%S-%f}.bin"
    path.write_bytes(data)
    print(f"[printer] {len(data)} bytes saved to {path}", flush=True)
    if queue is None:
        return
    sent = subprocess.run(["lp", "-d", queue, "-o", "raw", str(path)],
                          capture_output=True, text=True, timeout=SEND_TIMEOUT_SECONDS)
    if sent.returncode != 0:
        print(f"[printer] not sent to {queue}: {sent.stderr.strip()}", flush=True)
        return
    print(f"[printer] sent to {queue}: {sent.stdout.strip()}", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("adb")
    parser.add_argument("serial")
    parser.add_argument("--printer", help="Mac print queue, as listed by lpstat -v")
    arguments = parser.parse_args()
    JOBS.mkdir(parents=True, exist_ok=True)

    # stdin stays open for as long as this program runs; closing it unplugs the printer.
    guest = subprocess.Popen([arguments.adb, "-s", arguments.serial, "shell", "-T", "/data/local/tmp/fake_printer"],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    job = bytearray()
    try:
        while True:
            ready, _, _ = select.select([guest.stdout], [], [], QUIET_SECONDS if job else None)
            if not ready:
                finish_job(bytes(job), arguments.printer)
                job.clear()
                continue
            data = os.read(guest.stdout.fileno(), 65536)
            if not data:
                break
            job.extend(data)
    except KeyboardInterrupt:
        print("\n[printer] unplugged")
    finally:
        guest.stdin.close()
        if job:
            finish_job(bytes(job), arguments.printer)


if __name__ == "__main__":
    main()
