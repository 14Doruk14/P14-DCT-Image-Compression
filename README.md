# P14 – DCT-Based Image Compression (MATLAB)

EE451 group project. A JPEG-like still-image codec written from scratch in MATLAB
(no built-in `dct2`/`idct2`), with a packetized bit stream, a noisy-channel simulation
and an entropy-coding stage.

## Pipeline

| Stage | Files |
|---|---|
| RGB → YCbCr, crop to multiples of 16, 4:2:0 chroma subsampling | `init_encoder.m` |
| 8×8 block DCT (manual) | `apply_2d_dct.m`, `my_dct2.m` |
| Quantization with JPEG tables × Q; Q found for a target quality | `quantize_and_optimize.m` |
| Zig-zag + RLE, one packet per 8×8 block (sync, type, sequence, length, checksum) | `rle_encode.m`, `export_payload.m` |
| Receiver: packet checks, inverse RLE / zig-zag, dequantization, IDCT, upsampling | `decode_rle.m`, `inverse_zigzag.m`, `apply_inverse_dct.m`, `my_idct2.m`, `reconstruct_image.m` |
| MSE / PSNR / SSIM | `analyze_performance.m` |
| End-to-end runner and GUI | `main_p14.m`, `p14_gui.m` |

### Quality target (`quantize_and_optimize`)

* `'psnr'` – largest Q whose **Y-channel** PSNR ≥ target
* `'rgb'` – largest Q whose **end-to-end RGB** PSNR ≥ target
* `'q'` – Q given directly

Binary search on Q ∈ [0.05, 100] in 0.01 steps (~14 evaluations); the returned Q always meets
the target. RGB PSNR is lower than Y-PSNR at the same Q because the chroma channels are
subsampled 4:2:0 (peppers: Y 35 dB → RGB 28.7 dB; RGB 35 dB needs Y ≈ 46 dB).

## Extensions

### Noisy channel and error concealment
`channel_sim.m` (packet erasures + bit errors), `decode_rle_robust.m` (re-synchronises and keeps
every intact block), `conceal_blocks.m` (`none` / `dc` / `interp`), `run_channel_test.m`.

peppers, Y-PSNR 35 dB (error-free RGB 28.68 dB): the original receiver stops at the first bad
packet; the robust receiver with edge interpolation gives 28.36 dB at 5 % and 27.11 dB at 20 %
packet loss.

### Huffman entropy coding
`huffman_encode.m` / `huffman_decode.m` (`.p14h` file), `huffman_table.m`,
`huffman_table_from_bits.m`, `run_huffman_test.m`.
JPEG-style symbols: DPCM DC, (zero run, size) AC with EOB/ZRL, amplitude bits; four optimal
canonical tables per image (Y-DC, Y-AC, C-DC, C-AC). Lossless: decoding returns exactly the
same quantized blocks.

| image @ Y-PSNR | packet stream | Huffman | smaller by |
|---|---|---|---|
| peppers 40 dB | 87.0 KB | 14.0 KB | 6.2× |
| peppers 35 dB | 53.8 KB | 5.6 KB | 9.6× |
| lighthouse 35 dB | 155.3 KB | 24.8 KB | 6.3× |
| football 25 dB | 15.4 KB | 0.7 KB | 22.8× |

At the same bit rate the codec is now within ~0.1 dB of MATLAB's own JPEG on peppers.

### Size vs robustness: packetized Huffman
`huffman_packetize.m` (N blocks per packet, DC prediction restarts in every packet, CRC-16),
`huffman_decode_robust.m`, `crc16_ccitt.m`, `run_huffman_channel_test.m` (20 trials).

| format (peppers, 35 dB) | size | 5 % loss | 10 % loss | BER 1e-3 |
|---|---|---|---|---|
| group packets | 53.8 KB | 28.38 | 28.02 | 27.30 |
| Huffman N=4 | 18.1 KB | 28.00 | 27.28 | 26.48 |
| Huffman N=16 | 8.7 KB | 27.99 | 27.06 | 24.09 |
| Huffman N=256 | 5.8 KB | 25.90 | 22.96 | 12.09 |

RGB PSNR in dB, edge-interpolation concealment. Larger packets are smaller in total but a lost
packet removes a contiguous stripe that concealment cannot fill. CRC-16 accepted no damaged
block; the 1-byte checksum accepted 17.

## Running

MATLAB R2025b with the Image Processing Toolbox.

```matlab
run_benchmarks              % baseline table + streams in outputs/default (used by the GUI)
p14_gui                     % interactive GUI
main_p14('peppers.png', 35) % one image, target Y-PSNR 35 dB
run_channel_test            % outputs/channel
run_huffman_test            % outputs/huffman
run_huffman_channel_test    % outputs/huffman_channel
```
