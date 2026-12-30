# RV64GC Linux SoC for Nexys A7-100T

Final hardware build of a VexiiRiscv RV64GC (2 harts, 50 MHz, 64 KiB L2) + LiteX SoC
with DDR2, LiteEth and native 4-bit LiteSDCard. LP64D Linux 6.12.7 with OpenSBI v1.3
boots from microSD (FAT32 kernel + ext4 rootfs).

Target: Digilent Nexys A7-100T (XC7A100T-1CSG324C).

## Contents

- `bitstream/digilent_nexys4ddr.bit` — final FPGA bitstream
- `rtl/` — `digilent_nexys4ddr.v` wrapper, `VexiiRiscvLitex_eeb63916226c5c334c8f1d1a2ec33dbd.v` core netlist, RAM models
- `constraints/digilent_nexys4ddr.xdc` — pin/timing constraints
- `init/digilent_nexys4ddr_{rom,mem,sram}.init` — ROM/RAM initial contents

Note: the wrapper reads the `.init` files by relative path; keep them in the same
working directory as the Verilog sources when rebuilding with Vivado.
