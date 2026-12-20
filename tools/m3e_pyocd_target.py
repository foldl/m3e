"""pyOCD target definition for the M3E debug access port."""

from __future__ import annotations

from pyocd.coresight.coresight_target import CoreSightTarget
from pyocd.target import TARGET


TARGET_NAME = "m3e_cortex_m"


class M3ECoreSightTarget(CoreSightTarget):
    """Cortex-M target with the M3E SoC's single AHB-AP."""

    def create_discoverer(self) -> None:
        # AP0 is the only implemented access port. AP1-AP3 deliberately
        # terminate with FAULT, so declare the valid map before pyOCD scans.
        self.dp.valid_aps = (0,)
        super().create_discoverer()


TARGET[TARGET_NAME] = M3ECoreSightTarget


def session_options(frequency: int, connect_mode: str = "attach") -> dict:
    return {
        "target_override": TARGET_NAME,
        "frequency": frequency,
        "connect_mode": connect_mode,
    }
