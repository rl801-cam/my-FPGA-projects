# Digit recogniser — Nexys A7 (XC7A100T)

A 784 → 128 → 10 quantised MLP (hls4ml) with a UART wrapper. Host sends a
28×28 image, the board returns the predicted digit and shows it on the
rightmost 7-segment display.

```
rtl/        top_uart.v (UART FSM, 784-byte buffer, HLS handshake, argmax),
            uart_rx.v, uart_tx.v, sevenseg.v
hls/        generated MLP core: myproject.v + submodules + 2 weight ROMs (.dat)
bitstream/  top_uart.bit  (top module = top_uart)
```

## Use

Program the board with `bitstream/top_uart.bit` in Vivado Hardware Manager
(or `program_hw_devices`). The design is volatile: reprogram after power-off.

UART on the board's PROG/UART port, **115200 8N1**:

- Host → FPGA: `0xA5`, then 784 bytes `round(pixel/255*128)` (white ink on black,
  28×28 row-major).
- FPGA → host: 1 byte class (0–9), then 10 × `int16` little-endian logits
  (`ap_fixed<16,6>`, divide by 1024).

~80 ms per image.

## Notes

- The `.dat` files are the weight ROMs and must stay next to `hls/*.v`.
- Not included: pin constraints, Vivado build scripts, testbench, host code.
- hls4ml: `input_shape=(784,)` for a dense model; `io_parallel` cost scales with
  hidden width (128 → 47.8 % LUT, WNS +0.133 ns @ 100 MHz).
- `ap_start` must stay asserted until `ap_done`; negative activations need a
  signed type.
