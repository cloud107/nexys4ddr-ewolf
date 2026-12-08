ENTRY(_start)
MEMORY { ram (rwx) : ORIGIN = 0, LENGTH = 16K }
SECTIONS {
    .text : { KEEP(*(.text.start)) *(.text .text.*) } > ram
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ram
    .data : { *(.data .data.* .sdata .sdata.*) } > ram
    .bss : { *(.bss .bss.* .sbss .sbss.* COMMON) } > ram
    ASSERT(. <= 0x3800, "Firmware leaves less than 2 KiB for stack")
}
