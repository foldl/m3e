ENTRY(Boot_Handler)

MEMORY
{
    BOOT (rx) : ORIGIN = 0x00000000, LENGTH = 4K
}

SECTIONS
{
    .isr_vector :
    {
        KEEP(*(.isr_vector))
    } > BOOT

    .text :
    {
        *(.text*)
        *(.rodata*)
    } > BOOT

    /DISCARD/ :
    {
        *(.ARM.exidx*)
        *(.ARM.extab*)
        *(.comment)
    }
}
