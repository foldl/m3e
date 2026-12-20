#!/usr/bin/env python3
"""Enable or bypass the M3E instruction cache through writable boot RAM."""

from __future__ import annotations

import argparse
import time

from pyocd.core.helpers import ConnectHelper

try:
    from .m3e_pyocd_target import session_options
except ImportError:
    from m3e_pyocd_target import session_options


BOOT_ICACHE_ENABLE_ADDRESS = 0x0000_0FF8
HALT_BITS = (1 << 17) | (1 << 1)  # S_HALT and C_HALT
STATES = {
    "disabled": 0,
    "enabled": 1,
}


def parse_frequency(value: str) -> int:
    text = value.strip().lower()
    multiplier = 1
    if text.endswith("hz"):
        text = text[:-2].strip()
    if text.endswith("k"):
        multiplier = 1_000
        text = text[:-1]
    elif text.endswith("m"):
        multiplier = 1_000_000
        text = text[:-1]
    return int(float(text) * multiplier)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("state", choices=sorted(STATES))
    parser.add_argument("--probe")
    parser.add_argument("--frequency", default="100k")
    parser.add_argument("--no-run", action="store_true")
    args = parser.parse_args()

    probes = ConnectHelper.get_all_connected_probes(blocking=False)
    if args.probe:
        probes = [
            probe
            for probe in probes
            if args.probe.lower() in probe.unique_id.lower()
        ]
    if len(probes) != 1:
        raise SystemExit("Select exactly one CMSIS-DAP probe with --probe.")

    value = STATES[args.state]
    options = session_options(parse_frequency(args.frequency))
    with ConnectHelper.session_with_chosen_probe(
        unique_id=probes[0].unique_id,
        options=options,
    ) as session:
        target = session.target
        target.reset_and_halt()
        target.flush()
        dhcsr = int(target.read32(0xE000_EDF0))
        if (dhcsr & HALT_BITS) != HALT_BITS:
            raise RuntimeError(
                f"The CPU could not be held halted (DHCSR=0x{dhcsr:08X})."
            )

        target.write32(BOOT_ICACHE_ENABLE_ADDRESS, value)
        target.flush()
        actual = int(target.read32(BOOT_ICACHE_ENABLE_ADDRESS))
        if actual != value:
            raise RuntimeError(
                f"Boot RAM I-cache verify failed: expected {value}, read {actual}."
            )

        print(
            f"Boot RAM I-cache set to {args.state} ({value}) at "
            f"0x{BOOT_ICACHE_ENABLE_ADDRESS:08X}."
        )
        if not args.no_run:
            target.reset()
            target.flush()
            time.sleep(0.05)
            print("Core reset; bootloader applied the selected I-cache policy.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
