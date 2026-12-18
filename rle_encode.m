function [bitstream, packet_info] = rle_encode(Y_q, Cb_q, Cr_q, original_rows, original_cols, optimal_Q)
% RLE_ENCODE Per-8x8-block Zig-Zag scan, EOB-trimmed RLE, and compact byte-level packet framing.
%
% Each 8x8 quantized block is packaged as an independent self-contained packet
% with a compact 6-byte framing overhead (5-byte header + 1-byte checksum):
%
%   Byte 1      : SYNC_ID     = 0xAA (170)  -> Fixed Packet Header Identifier
%   Byte 2      : TYPE_CTRL   = (PKT_TYPE * 16) + NEXT_PKT_TYPE
%                               PKT_TYPE: 0=Meta, 1=Y, 2=Cb, 3=Cr, 4=EOF
%   Bytes 3..4  : BLOCK_SEQ   = uint16 (little-endian) 8x8 block index within channel
%                               (1..N_blocks, cyclic mod 65535; 0 for Meta/EOF)
%   Byte 5      : PAYLOAD_LEN = uint8 number of int16 tokens L (0 <= L <= 96)
%                               Trailing zeros after the last non-zero coeff are omitted (implicit EOB).
%   Bytes 6..   : PAYLOAD     = L signed int16 values (2*L bytes, little-endian)
%   Last Byte   : CHECKSUM    = mod(sum(header_bytes) + sum(payload_bytes), 255)

SYNC_ID  = uint8(170); % 0xAA Packet Header Identifier
PKT_META = uint8(0);
PKT_Y    = uint8(1);
PKT_CB   = uint8(2);
PKT_CR   = uint8(3);
PKT_EOF  = uint8(4);

% Standard 8x8 Zig-Zag Scan Indices (column-major MATLAB indexing)
zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];

% Validate quantized values fit safely in signed int16 range
if any(abs(Y_q(:)) > 32767) || any(abs(Cb_q(:)) > 32767) || any(abs(Cr_q(:)) > 32767)
    error('rle_encode: Quantized coefficient exceeds int16 limit (32767).');
end

[hY, wY] = size(Y_q);
[hC, wC] = size(Cb_q);
nY  = (hY / 8) * (wY / 8);
nCb = (hC / 8) * (wC / 8);
nCr = (hC / 8) * (wC / 8);
total_pkts = 1 + nY + nCb + nCr + 1; % Meta + Y blocks + Cb blocks + Cr blocks + EOF

fprintf('Applying per-8x8-block Zig-Zag, EOB-RLE, and compact framing...\n');

% Preallocate generous uint8 byte buffer (max 6 + 96*2 = 198 bytes per 8x8 block)
max_bytes = total_pkts * 198 + 32;
buf = zeros(1, max_bytes, 'uint8');
cursor = 1;
payload_bytes_total = 0;

% 1. Metadata Packet (PKT_META -> PKT_Y)
scaled_Q = round(optimal_Q * 100); % Exact 0.01 Q precision inside int16 (up to Q=327.67)
meta_payload = int16([original_rows, original_cols, scaled_Q]);
[buf, cursor, pb] = write_packet(buf, cursor, SYNC_ID, PKT_META, PKT_Y, 0, meta_payload);
payload_bytes_total = payload_bytes_total + pb;

% 2. Y Channel 8x8 Block Packets (last Y block points to PKT_CB)
[buf, cursor, pb] = encode_channel_blocks(buf, cursor, Y_q, zigzag_order, SYNC_ID, PKT_Y, PKT_CB);
payload_bytes_total = payload_bytes_total + pb;

% 3. Cb Channel 8x8 Block Packets (last Cb block points to PKT_CR)
[buf, cursor, pb] = encode_channel_blocks(buf, cursor, Cb_q, zigzag_order, SYNC_ID, PKT_CB, PKT_CR);
payload_bytes_total = payload_bytes_total + pb;

% 4. Cr Channel 8x8 Block Packets (last Cr block points to PKT_EOF)
[buf, cursor, pb] = encode_channel_blocks(buf, cursor, Cr_q, zigzag_order, SYNC_ID, PKT_CR, PKT_EOF);
payload_bytes_total = payload_bytes_total + pb;

% 5. End-Of-Frame Packet (PKT_EOF -> 0)
[buf, cursor, pb] = write_packet(buf, cursor, SYNC_ID, PKT_EOF, uint8(0), 0, int16([]));
payload_bytes_total = payload_bytes_total + pb;

bitstream = buf(1 : cursor - 1);

% Compute compression and packetization metrics (exact on-disk uint8 bytes)
pad_r = floor(original_rows / 16) * 16;
pad_c = floor(original_cols / 16) * 16;
uncompressed_bytes = pad_r * pad_c * 3;
total_bytes        = numel(bitstream);
header_bytes       = total_pkts * 6; % 5-byte compact header + 1-byte checksum per packet
byte_cr            = uncompressed_bytes / total_bytes;

packet_info = struct( ...
    'total_packets', total_pkts, ...
    'y_packets', nY, ...
    'cb_packets', nCb, ...
    'cr_packets', nCr, ...
    'payload_bytes', payload_bytes_total, ...
    'header_bytes', header_bytes, ...
    'total_bytes', total_bytes, ...
    'uncompressed_bytes', uncompressed_bytes, ...
    'byte_cr', byte_cr, ...
    'overhead_pct', 100 * header_bytes / total_bytes);

fprintf('\n--- Compact 8x8 Block Packet Stream Ready ---\n');
fprintf('Packets Created      : %d total (1 Meta, %d Y, %d Cb, %d Cr, 1 EOF)\n', ...
    total_pkts, nY, nCb, nCr);
fprintf('Uncompressed RGB Size: %d bytes\n', uncompressed_bytes);
fprintf('Packetized Size      : %d bytes (Payload: %d B, Compact Headers+CRC: %d B = %.2f%%)\n', ...
    total_bytes, payload_bytes_total, header_bytes, packet_info.overhead_pct);
fprintf('True Byte-Based CR   : %.2fx (%.1f%% storage reduction)\n', ...
    byte_cr, (1 - total_bytes / uncompressed_bytes) * 100);
end

function [buf, cursor, pb_sum] = encode_channel_blocks(buf, cursor, channel, zigzag_order, sync_id, ch_type, next_ch_type)
[h, w] = size(channel);
total_blks = (h / 8) * (w / 8);
blk_idx = 0;
pb_sum = 0;

for r = 1:8:h
    for c = 1:8:w
        blk_idx = blk_idx + 1;
        blk = channel(r:r+7, c:c+7);
        zz = blk(zigzag_order);

        % Implicit EOB: encode only up to the last non-zero Zig-Zag coefficient
        last_nz = find(zz ~= 0, 1, 'last');
        if isempty(last_nz)
            rle_tokens = int16([]);
        else
            rle_tokens = rle_single_block(zz(1:last_nz));
        end

        if blk_idx < total_blks
            next_type = ch_type;
        else
            next_type = next_ch_type;
        end

        seq16 = mod(blk_idx - 1, 65535) + 1;
        [buf, cursor, pb] = write_packet(buf, cursor, sync_id, ch_type, next_type, seq16, rle_tokens);
        pb_sum = pb_sum + pb;
    end
end
end

function tokens = rle_single_block(zz_active)
% RLE for active prefix of one 8x8 block (length <= 64, worst-case output <= 96 int16 tokens)
tmp = zeros(1, 96, 'int16');
pos = 0;
zrun = 0;
for i = 1:numel(zz_active)
    val = zz_active(i);
    if val == 0
        zrun = zrun + 1;
    else
        if zrun > 0
            tmp(pos + 1) = int16(0);
            tmp(pos + 2) = int16(zrun);
            pos = pos + 2;
            zrun = 0;
        end
        pos = pos + 1;
        tmp(pos) = int16(val);
    end
end
tokens = tmp(1:pos);
end

function [buf, cursor, payload_bytes_len] = write_packet(buf, cursor, sync_id, curr_type, next_type, seq16, payload_i16)
L = numel(payload_i16);
if L > 255
    error('rle_encode: Packet payload length %d exceeds uint8 limit (255).', L);
end

type_ctrl = uint8(double(curr_type) * 16 + double(next_type));
seq_lo = uint8(bitand(seq16, 255));
seq_hi = uint8(bitshift(seq16, -8));
hdr = [sync_id, type_ctrl, seq_lo, seq_hi, uint8(L)];

if L > 0
    payload_bytes = typecast(int16(payload_i16(:)'), 'uint8');
else
    payload_bytes = uint8([]);
end
payload_bytes_len = numel(payload_bytes);

checksum = uint8(mod(sum(double(hdr)) + sum(double(payload_bytes)), 255));

frame_len = 5 + payload_bytes_len + 1;
buf(cursor : cursor + 4) = hdr;
if payload_bytes_len > 0
    buf(cursor + 5 : cursor + 4 + payload_bytes_len) = payload_bytes;
end
buf(cursor + 5 + payload_bytes_len) = checksum;
cursor = cursor + frame_len;
end
