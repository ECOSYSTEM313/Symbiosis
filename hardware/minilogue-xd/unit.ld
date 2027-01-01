/* The xd copies the payload to the start of each voice's 32 KiB SRAM. */
ENTRY(entry)
MEMORY {
    RAM (rwx) : ORIGIN = 0x20000000, LENGTH = 32K
}
SECTIONS {
    .hooks : { KEEP(*(.hooks)) } > RAM
    .text : { *(.text .text.*) } > RAM
    .rodata : { *(.rodata .rodata.*) } > RAM
    .data : { *(.data .data.*) } > RAM
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) } > RAM
    /DISCARD/ : { *(.ARM.exidx* .ARM.extab* .eh_frame*) }
}
ASSERT(ADDR(.hooks) == 0x20000000 && SIZEOF(.hooks) == 64, "Bad xd oscillator header")
ASSERT(. <= 0x20007000, "Keep at least 4 KiB free for stack and host")
