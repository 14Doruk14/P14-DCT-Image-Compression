function [Y_q, Cb_q, Cr_q, original_rows, original_cols, optimal_Q, lost, rx_stats] = huffman_decode_robust(data)
% HUFFMAN_DECODE_ROBUST Error-resilient receiver for the huffman_packetize stream.
%   - A block packet is accepted only if its header is in range, its CRC-16 matches AND its
%     Huffman bits decode to exactly the announced number of blocks.
%   - After a bad or missing packet it re-synchronises byte by byte on the next valid 0xAA packet.
%   - The first-block field tells where the packet's blocks belong, so a lost packet only
%     costs its own blocks; they are marked in lost.Y / lost.Cb / lost.Cr (row-by-row block
%     order, same as decode_rle_robust) for conceal_blocks.
%   Returns the quantized channels (lost blocks = 0), ready for apply_inverse_dct.
%   Assumption (as in channel_sim): the Meta packet arrives intact.

zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];
data = double(data(:)');
n = numel(data);

% 1. Meta packet: first valid type-0 packet in the stream
meta = [];
cursor = 1;
while cursor + 5 <= n
    if data(cursor) == 170 && data(cursor + 1) == 0
        L = u16(data, cursor + 2);
        e = cursor + 3 + L + 2;
        if e <= n && crc16_ccitt(data(cursor + 1:e - 2)) == u16(data, e - 1)
            meta = data(cursor + 4:cursor + 3 + L);
            cursor = e + 1;
            break;
        end
    end
    cursor = cursor + 1;
end
if isempty(meta)
    error('huffman_decode_robust: No valid Meta packet: image size, Q and tables unknown.');
end
original_rows = u16(meta, 1);
original_cols = u16(meta, 3);
optimal_Q = u16(meta, 5) / 100;
p = 9;
nsym = [17, 256, 17, 256];
tables = cell(1, 4);
for t = 1:4
    bits = meta(p:p + 15);
    k = sum(bits);
    tables{t} = huffman_table_from_bits(bits, meta(p + 16:p + 15 + k), nsym(t));
    p = p + 16 + k;
end

pad_r = floor(original_rows / 16) * 16;
pad_c = floor(original_cols / 16) * 16;
dims = [pad_r, pad_c; pad_r / 2, pad_c / 2; pad_r / 2, pad_c / 2];
nb = dims(:, 1)' .* dims(:, 2)' / 64;
tab_of = [1 2; 3 4; 3 4];
blocks = {zeros(64, nb(1)), zeros(64, nb(2)), zeros(64, nb(3))};   % zig-zag vectors
got = {false(1, nb(1)), false(1, nb(2)), false(1, nb(3))};

% 2. Block packets
accepted = 0;
rejected = 0;
while cursor + 10 <= n
    ok = false;
    if data(cursor) == 170
        ch = data(cursor + 1);
        if ch >= 1 && ch <= 3
            first = u16(data, cursor + 2);
            count = u16(data, cursor + 4);
            L = u16(data, cursor + 6);
            e = cursor + 8 + L + 1;            % index of the last CRC byte
            if first >= 1 && count >= 1 && first + count - 1 <= nb(ch) && L >= 1 && e <= n ...
                    && crc16_ccitt(data(cursor + 1:e - 2)) == u16(data, e - 1)
                try
                    zz = decode_blocks(data(cursor + 8:cursor + 7 + L), count, ...
                        tables{tab_of(ch, 1)}, tables{tab_of(ch, 2)});
                    blocks{ch}(:, first:first + count - 1) = zz;
                    got{ch}(first:first + count - 1) = true;
                    ok = true;
                catch
                    % CRC matched but the bits are not a valid set of blocks: reject
                end
            end
        end
        if ~ok
            rejected = rejected + 1;
        end
    end
    if ok
        accepted = accepted + 1;
        cursor = e + 1;
    else
        cursor = cursor + 1;                % re-synchronise
    end
end

% 3. Zig-zag vectors -> channels
out = cell(1, 3);
for ch = 1:3
    h = dims(ch, 1);
    w = dims(ch, 2);
    img = zeros(h, w);
    b = 0;
    for r = 1:8:h
        for c = 1:8:w
            b = b + 1;
            blk = zeros(8, 8);
            blk(zigzag_order) = blocks{ch}(:, b);
            img(r:r+7, c:c+7) = blk;
        end
    end
    out{ch} = img;
end
[Y_q, Cb_q, Cr_q] = out{:};
lost = struct('Y', ~got{1}, 'Cb', ~got{2}, 'Cr', ~got{3});
rx_stats = struct('accepted_packets', accepted, 'rejected_candidates', rejected, ...
    'lost_blocks', nnz(lost.Y) + nnz(lost.Cb) + nnz(lost.Cr), 'total_blocks', sum(nb));
end

function v = u16(b, i)
v = b(i) + 256 * b(i + 1);
end

function zz_all = decode_blocks(payload, count, dc_tab, ac_tab)
% Decode exactly 'count' blocks; error if the bits are inconsistent.
n_bits = 8 * numel(payload);
bits = reshape(bitget(repmat(payload, 8, 1), repmat((8:-1:1)', 1, numel(payload))), 1, []);
bits = [bits, zeros(1, 16)];
win = filter(2.^(0:15), 1, bits);
win = win(16:end);

zz_all = zeros(64, count);
pos = 1;
prev_dc = 0;
for b = 1:count
    [s, pos] = read_symbol(dc_tab, win, pos);
    [d, pos] = read_amplitude(s, win, pos);
    prev_dc = prev_dc + d;
    zz_all(1, b) = prev_dc;
    k = 2;
    while k <= 64
        [sym, pos] = read_symbol(ac_tab, win, pos);
        if sym == 0
            break;
        elseif sym == 240
            k = k + 16;
            continue;
        end
        s = mod(sym, 16);
        if s == 0
            error('bad AC symbol');
        end
        k = k + floor(sym / 16);
        if k > 64
            error('run past end of block');
        end
        [zz_all(k, b), pos] = read_amplitude(s, win, pos);
        k = k + 1;
    end
    if k > 65 || pos > n_bits + 1
        error('block overruns packet');
    end
end
if n_bits - (pos - 1) >= 8
    error('unused bytes at end of packet');
end
end

function [sym, pos] = read_symbol(tab, win, pos)
if pos > numel(win)
    error('read past end');
end
i = win(pos) + 1;
l = tab.lut_len(i);
if l == 0
    error('invalid code');
end
sym = tab.lut_sym(i);
pos = pos + l;
end

function [v, pos] = read_amplitude(s, win, pos)
if s == 0
    v = 0;
    return;
end
if pos > numel(win)
    error('read past end');
end
a = floor(win(pos) / 2^(16 - s));
pos = pos + s;
if a < 2^(s - 1)
    v = a - 2^s + 1;
else
    v = a;
end
end
