ENTRY(_start)
MEMORY {
    ram (rwx) : ORIGIN = 0, LENGTH = DEFINED(nexys_ram_bytes) ? nexys_ram_bytes : 128K
    sprites (r) : ORIGIN = 0x11000000, LENGTH = 128K
}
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
    ASSERT(. <= ORIGIN(ram) + LENGTH(ram) - 4K, "Firmware leaves less than 4 KiB for stack")
    .sprite_rom : { *(.sprite_rom) } > sprites
    ASSERT(SIZEOF(.sprite_rom) <= 128K, "Sprite ROM exceeds its window")
}
