#ifndef M3E_SYSTEM_H
#define M3E_SYSTEM_H

#include <stdint.h>

extern uint32_t SystemCoreClock;

void SystemInit(void);
void SystemCoreClockUpdate(void);

#endif
