function [Y_seq, Cb_seq, Cr_seq, pad_r, pad_c, optimal_Q, rx_stats] = decode_rle(filename)
% DECODE_RLE Reads compact 8x8 block packetized .bin byte stream, validates every packet's
%            SYNC_ID, PKT_TYPE -> NEXT_PKT_TYPE chaining, BLOCK_SEQ ordering, and CHECKSUM,
%            then reconstructs the full 64-element Zig-Zag sequence per 8x8 block (implicit EOB).

SYNC_ID  = 170; % 0xAA Packet Header Identifier
PKT_META = 0;
PKT_Y    = 1;
PKT_CB   = 2;
PKT_CR   = 3;
PKT_EOF  = 4;

fileID = fopen(filename, 'r');
if fileID == -1
    error('File not found: %s. Please check the file name and path.', filename);
end

data = fread(fileID, inf, '*uint8');
fclose(fileID);
data = data(:)'; % Row vector of uint8 bytes

fprintf('--- Receiver Started (Compact 8x8 Block Packet Stream) ---\n');

cursor = 1;
n_total = numel(data);
expected_next_type = PKT_META;
verified_pkts = 0;
eof_received = false;

original_rows = 0;
original_cols = 0;
pad_r = 0;
pad_c = 0;
optimal_Q = 0;

Y_seq  = [];
Cb_seq = [];
Cr_seq = [];
y_blk_count  = 0;
cb_blk_count = 0;
cr_blk_count = 0;
nY_expected  = 0;
nC_expected  = 0;

while cursor <= n_total
    if cursor + 5 > n_total
        error('decode_rle: Truncated packet header at byte offset %d.', cursor);
    end

    % Parse 5-byte compact header
    sync_id     = double(data(cursor));
    type_ctrl   = double(data(cursor + 1));
    pkt_type    = floor(type_ctrl / 16);
    next_type   = mod(type_ctrl, 16);
    block_seq   = double(data(cursor + 2)) + 256 * double(data(cursor + 3));
    payload_len = double(data(cursor + 4)); % Number of int16 tokens

    % 1. Verify Packet Header Identifier (SYNC_ID)
    if sync_id ~= SYNC_ID
        error('decode_rle: Sync mismatch at byte offset %d (got 0x%02X, expected 0x%02X).', ...
            cursor, sync_id, SYNC_ID);
    end

    % 2. Verify Packet Type matches previous packet's NEXT_PKT_TYPE identifier
    if pkt_type ~= expected_next_type
        error('decode_rle: Unexpected packet type %d at packet #%d (expected %d from previous header).', ...
            pkt_type, verified_pkts + 1, expected_next_type);
    end

    % Bounds check for payload + 1-byte checksum
    payload_bytes_len = payload_len * 2;
    payload_start = cursor + 5;
    payload_end   = payload_start + payload_bytes_len - 1;
    checksum_idx  = payload_end + 1;
    if checksum_idx > n_total
        error('decode_rle: Truncated payload/checksum in packet #%d.', verified_pkts + 1);
    end

    % 3. Verify 1-byte Checksum over header + payload bytes
    hdr_bytes = data(cursor : cursor + 4);
    if payload_bytes_len > 0
        payload_bytes = data(payload_start : payload_end);
        calc_checksum = mod(sum(double(hdr_bytes)) + sum(double(payload_bytes)), 255);
        payload_vals  = double(typecast(payload_bytes, 'int16'));
    else
        calc_checksum = mod(sum(double(hdr_bytes)), 255);
        payload_vals  = [];
    end

    rx_checksum = double(data(checksum_idx));
    if rx_checksum ~= calc_checksum
        error('decode_rle: Checksum failure in packet #%d (rx=%d, calc=%d).', ...
            verified_pkts + 1, rx_checksum, calc_checksum);
    end

    verified_pkts = verified_pkts + 1;

    % 4. Dispatch by packet type and verify per-channel 8x8 BLOCK_SEQ ordering
    switch pkt_type
        case PKT_META
            if payload_len ~= 3 || block_seq ~= 0
                error('decode_rle: Invalid Metadata packet structure (L=%d, seq=%d).', payload_len, block_seq);
            end
            original_rows = payload_vals(1);
            original_cols = payload_vals(2);
            optimal_Q     = payload_vals(3) / 100.0;

            pad_r = floor(original_rows / 16) * 16;
            pad_c = floor(original_cols / 16) * 16;
            nY_expected = (pad_r / 8) * (pad_c / 8);
            nC_expected = (pad_r / 16) * (pad_c / 16);

            Y_seq  = zeros(1, nY_expected * 64);
            Cb_seq = zeros(1, nC_expected * 64);
            Cr_seq = zeros(1, nC_expected * 64);

            fprintf('Packet #%d [META]: Size %dx%d (Processed %dx%d), Q = %.2f -> Next Type = %d\n', ...
                verified_pkts, original_rows, original_cols, pad_r, pad_c, optimal_Q, next_type);

        case PKT_Y
            y_blk_count = y_blk_count + 1;
            exp_seq = mod(y_blk_count - 1, 65535) + 1;
            if block_seq ~= exp_seq
                error('decode_rle: Out-of-order Y block packet (got seq %d, expected %d).', block_seq, exp_seq);
            end
            if y_blk_count > nY_expected
                error('decode_rle: Received more Y 8x8 blocks than expected (%d).', nY_expected);
            end
            idx0 = (y_blk_count - 1) * 64 + 1;
            Y_seq(idx0 : idx0 + 63) = decode_single_block(payload_vals);

        case PKT_CB
            cb_blk_count = cb_blk_count + 1;
            exp_seq = mod(cb_blk_count - 1, 65535) + 1;
            if block_seq ~= exp_seq
                error('decode_rle: Out-of-order Cb block packet (got seq %d, expected %d).', block_seq, exp_seq);
            end
            if cb_blk_count > nC_expected
                error('decode_rle: Received more Cb 8x8 blocks than expected (%d).', nC_expected);
            end
            idx0 = (cb_blk_count - 1) * 64 + 1;
            Cb_seq(idx0 : idx0 + 63) = decode_single_block(payload_vals);

        case PKT_CR
            cr_blk_count = cr_blk_count + 1;
            exp_seq = mod(cr_blk_count - 1, 65535) + 1;
            if block_seq ~= exp_seq
                error('decode_rle: Out-of-order Cr block packet (got seq %d, expected %d).', block_seq, exp_seq);
            end
            if cr_blk_count > nC_expected
                error('decode_rle: Received more Cr 8x8 blocks than expected (%d).', nC_expected);
            end
            idx0 = (cr_blk_count - 1) * 64 + 1;
            Cr_seq(idx0 : idx0 + 63) = decode_single_block(payload_vals);

        case PKT_EOF
            if block_seq ~= 0 || payload_len ~= 0
                error('decode_rle: Invalid EOF packet structure.');
            end
            eof_received = true;
            cursor = checksum_idx + 1;
            break;

        otherwise
            error('decode_rle: Unknown packet type %d at packet #%d.', pkt_type, verified_pkts);
    end

    expected_next_type = next_type;
    cursor = checksum_idx + 1;
end

expected_total_pkts = 1 + nY_expected + nC_expected + nC_expected + 1;
if ~eof_received || y_blk_count ~= nY_expected || cb_blk_count ~= nC_expected || cr_blk_count ~= nC_expected
    error('decode_rle: Incomplete transmission (EOF=%d, Y=%d/%d, Cb=%d/%d, Cr=%d/%d).', ...
        eof_received, y_blk_count, nY_expected, cb_blk_count, nC_expected, cr_blk_count, nC_expected);
end

fprintf('All %d/%d 8x8-block packets verified (Sync, Next-Type, Block-Seq, Checksum OK).\n', ...
    verified_pkts, expected_total_pkts);

rx_stats = struct( ...
    'verified_packets', verified_pkts, ...
    'total_packets', expected_total_pkts, ...
    'y_packets', y_blk_count, ...
    'cb_packets', cb_blk_count, ...
    'cr_packets', cr_blk_count, ...
    'file_bytes', n_total);

fprintf('Inverse RLE Completed. Decoded lengths: Y=%d, Cb=%d, Cr=%d.\n', ...
    numel(Y_seq), numel(Cb_seq), numel(Cr_seq));
end

function blk64 = decode_single_block(tokens)
% Expand RLE tokens for a single 8x8 block; remaining entries stay 0 (implicit EOB)
blk64 = zeros(1, 64);
out_pos = 1;
i = 1;
n = numel(tokens);
while i <= n
    if tokens(i) == 0
        if i + 1 > n
            error('decode_rle: Truncated zero-run token inside 8x8 block.');
        end
        zcount = tokens(i + 1);
        out_pos = out_pos + zcount;
        i = i + 2;
    else
        blk64(out_pos) = tokens(i);
        out_pos = out_pos + 1;
        i = i + 1;
    end
    if out_pos - 1 > 64
        error('decode_rle: Decoded 8x8 block exceeded 64 coefficients.');
    end
end
end
