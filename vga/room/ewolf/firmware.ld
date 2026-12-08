ENTRY(_start)
MEMORY { ram (rwx) : ORIGIN = 0, LENGTH = 128K }
SECTIONS {
    .text : { KEEP(*(.text.start)) *(.text .text.*) } > ram
    .rodata : { *(.rodata .rodata.* .srodata .srodata.* .romchunk) } > ram
    .data : { *(.data .data.* .sdata .sdata.*) } > ram
    .bss (NOLOAD) : {
        . = ALIGN(4);
        bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        bss_end = .;
    } > ram
    ASSERT(. <= 0x1f000, "Firmware leaves less than 4 KiB for stack")
}
