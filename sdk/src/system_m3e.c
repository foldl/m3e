#include "m3e/device.h"
#include "m3e/system.h"

uint32_t SystemCoreClock = M3E_SYSCLK_HZ;

void SystemInit(void)
{
    SystemCoreClock = M3E_SYSCLK_HZ;
}

void SystemCoreClockUpdate(void)
{
    SystemCoreClock = M3E_SYSCLK_HZ;
}
