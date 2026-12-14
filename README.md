# P14 — DCT-Based Image Compression (MATLAB)

Communication Systems II group project: a JPEG-like image codec that reaches a target PSNR, writes a binary payload for a simulated channel, and decodes it back.

## Pipeline

**Encoder:** RGB → YCbCr + 4:2:0 chroma subsampling (`init_encoder`) → 8×8 block DCT (`apply_2d_dct`) → quantization with a scaled JPEG table, binary search on the scale to hit the target PSNR (`quantize_and_optimize`) → zig-zag + run-length coding with a header (`rle_encode`) → int16 `.bin` payload (`export_payload`).

**Decoder:** `decode_rle` → `inverse_zigzag` → dequantization + inverse DCT (`apply_inverse_dct`) → upsampling and YCbCr → RGB, crop to the original size (`reconstruct_image`) → MSE / PSNR (`analyze_performance`).

## Tools

| File | What it does |
|---|---|
| `p14_pipeline.m` | Runs the whole encoder + decoder chain for one image and target PSNR |
| `run_all.m` | Batch run over `images/` and several PSNR targets, results to `outputs/` |
| `P14_arayuz.m` | GUI (uifigure): load an image, choose PSNR, compress, save, plot the rate–quality curve |
| `p14_video.m` | Video: compresses every frame with the same P14 codec (Q found on the first frame for the target PSNR, or per frame), writes one `.p14v` file, decodes it back from the file only (`p14_video_coz.m`), reports per-frame PSNR/size, ratio and bit rate, writes the decoded and side-by-side videos |
| `p14_kare_kodla.m`, `p14_kare_coz.m`, `p14_q_bul.m` | Fast, figure-free versions of the group chain for many frames: same tables, zig-zag, RLE and payload format; `p14_video_dogrula.m` checks they give a bit-identical bitstream and image (~40× faster) |
| `oran_kalite_egrisi.m` | Rate–distortion curve: P14 vs. MATLAB JPEG at the same bits per pixel |

Run in MATLAB from this folder: `P14_arayuz`, `run_all` or `p14_video('xylophone.mp4', 35)`.

## Status

- [x] Encoder, decoder, GUI, rate–quality comparison with JPEG
- [x] Video (frame by frame, Motion-JPEG style): `xylophone.mp4` 320×240, 141 frames → 7.2× smaller, ~31 dB RGB, ~59 frames/s encode+decode
- [ ] Huffman coding
- [ ] Channel simulation (bit errors)
