function [Y_seq, Cb_seq, Cr_seq, pad_r, pad_c, optimal_Q, lost, rx_stats] = decode_rle_robust(data)
% DECODE_RLE_ROBUST Error-resilient receiver for the compact 8x8 block packet stream.
%   Same packet format and outputs as decode_rle, but instead of stopping at the first bad packet
%   it keeps going:
%     - A packet is accepted only if SYNC_ID, PKT_TYPE, PAYLOAD_LEN, CHECKSUM, BLOCK_SEQ range and
%       its RLE content are all valid.
%     - After a bad or missing packet the receiver re-synchronises by searching byte by byte for
%       the next 0xAA that starts a valid packet.
%     - BLOCK_SEQ tells where every accepted block belongs, so a lost packet only costs its own
%       8x8 block, not the rest of the image.
%   lost.Y / lost.Cb / lost.Cr : logical vectors (block order of inverse_zigzag) of blocks that
%   never arrived intact -> pass them to conceal_blocks.
%
%   data: uint8 byte stream (e.g. channel_sim output) or a .bin file name.

SYNC_ID = 170;
PKT_META = 0; PKT_Y = 1; PKT_CB = 2; PKT_CR = 3; PKT_EOF = 4;

if ischar(data) || isstring(data)
    fid = fopen(data, 'r');
    if fid == -1
        error('decode_rle_robust: File not found: %s', data);
    end
    data = fread(fid, inf, '*uint8');
    fclose(fid);
end
data = uint8(data(:)');
n = numel(data);

have_meta = false;
eof_received = false;
pad_r = 0; pad_c = 0; optimal_Q = 0; nY = 0; nC = 0;
Y_seq = []; Cb_seq = []; Cr_seq = [];
got = {[], [], []};
accepted = 0;
rejected = 0;          % candidate packets (0xAA found) that failed a check
skipped_bytes = 0;     % bytes thrown away while searching for the next valid packet

cursor = 1;
while cursor + 5 <= n
    if data(cursor) ~= SYNC_ID
        cursor = cursor + 1;
        skipped_bytes = skipped_bytes + 1;
        continue;
    end

    pkt_type = floor(double(data(cursor + 1)) / 16);
    seq      = double(data(cursor + 2)) + 256 * double(data(cursor + 3));
    L        = double(data(cursor + 4));
    chk_idx  = cursor + 5 + 2 * L;

    ok = pkt_type <= PKT_EOF && L <= 96 && chk_idx <= n;
    if ok
        ok = mod(sum(double(data(cursor : chk_idx - 1))), 255) == double(data(chk_idx));
    end
    if ok && L > 0
        vals = double(typecast(data(cursor + 5 : chk_idx - 1), 'int16'));
    else
        vals = [];
    end

    if ok
        switch pkt_type
            case PKT_META
                ok = ~have_meta && L == 3 && seq == 0;
                if ok
                    pad_r = floor(vals(1) / 16) * 16;
                    pad_c = floor(vals(2) / 16) * 16;
                    optimal_Q = vals(3) / 100;
                    nY = (pad_r / 8) * (pad_c / 8);
                    nC = (pad_r / 16) * (pad_c / 16);
                    if nY > 65535
                        error('decode_rle_robust: More than 65535 blocks, BLOCK_SEQ wraps around.');
                    end
                    Y_seq = zeros(1, nY * 64); Cb_seq = zeros(1, nC * 64); Cr_seq = zeros(1, nC * 64);
                    got = {false(1, nY), false(1, nC), false(1, nC)};
                    have_meta = true;
                end
            case {PKT_Y, PKT_CB, PKT_CR}
                if have_meta
                    n_blk = [nY, nC, nC];
                    n_blk = n_blk(pkt_type);
                    ok = seq >= 1 && seq <= n_blk && ~got{pkt_type}(seq);
                    if ok
                        blk = expand_block(vals);
                        ok = ~isempty(blk);
                    end
                    if ok
                        idx = (seq - 1) * 64 + (1:64);
                        switch pkt_type
                            case PKT_Y,  Y_seq(idx)  = blk;
                            case PKT_CB, Cb_seq(idx) = blk;
                            case PKT_CR, Cr_seq(idx) = blk;
                        end
                        got{pkt_type}(seq) = true;
                    end
                else
                    ok = false;
                end
            case PKT_EOF
                ok = L == 0 && seq == 0;
                eof_received = ok;
        end
    end

    if ok
        accepted = accepted + 1;
        cursor = chk_idx + 1;
        if eof_received
            break;
        end
    else
        rejected = rejected + 1;
        cursor = cursor + 1;   % false 0xAA or damaged packet: resynchronise from the next byte
    end
end

if ~have_meta
    error('decode_rle_robust: Metadata packet lost, image size and Q are unknown.');
end

lost = struct('Y', ~got{1}, 'Cb', ~got{2}, 'Cr', ~got{3});
rx_stats = struct( ...
    'accepted_packets', accepted, ...
    'rejected_candidates', rejected, ...
    'skipped_bytes', skipped_bytes, ...
    'eof_received', eof_received, ...
    'lost_y', nnz(lost.Y), 'lost_cb', nnz(lost.Cb), 'lost_cr', nnz(lost.Cr), ...
    'total_blocks', nY + 2 * nC, ...
    'lost_blocks', nnz(lost.Y) + nnz(lost.Cb) + nnz(lost.Cr));
end

function blk64 = expand_block(tokens)
% Expand RLE tokens of one 8x8 block ([0, run] = run zeros). Returns [] if the tokens are not a
% valid block (more than 64 coefficients, bad run length), i.e. corruption the checksum missed.
blk64 = zeros(1, 64);
pos = 1;
i = 1;
nt = numel(tokens);
while i <= nt
    if tokens(i) == 0
        if i == nt || tokens(i + 1) < 1
            blk64 = [];
            return;
        end
        pos = pos + tokens(i + 1);
        i = i + 2;
    else
        if pos > 64
            blk64 = [];
            return;
        end
        blk64(pos) = tokens(i);
        pos = pos + 1;
        i = i + 1;
    end
end
if pos > 65
    blk64 = [];
end
end
