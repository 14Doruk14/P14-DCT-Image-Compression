function stats = huffman_encode(Y_q, Cb_q, Cr_q, original_rows, original_cols, optimal_Q, filename)
% HUFFMAN_ENCODE JPEG-style entropy coding of the quantized 8x8 blocks -> .p14h file.
%   Same input as rle_encode (quantized Y/Cb/Cr, same Zig-Zag, same block order),
%   but instead of writing every RLE token as a 2-byte int16 it writes:
%     DC : difference to the previous block's DC (DPCM)  -> Huffman(size) + size amplitude bits
%     AC : (zero run, size) pairs                        -> Huffman(run*16+size) + size amplitude bits
%          EOB (symbol 0x00) after the last non-zero coefficient, ZRL (0xF0) = 16 zeros
%   size = number of bits of |value|; amplitude = value (v > 0) or v + 2^size - 1 (v < 0).
%   Four optimal tables built from THIS image's statistics: Y-DC, Y-AC, C-DC, C-AC
%   (Cb and Cr share the chroma tables, as in JPEG).
%
% File layout (.p14h, little-endian):
%   'P14H' | uint16 rows | uint16 cols | uint16 round(Q*100)
%   4 x [16 bytes code-length counts | symbols (1 byte each)]
%   uint32 data length | Huffman bit stream (MSB first, padded with 1s)

zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];

if any(abs([Y_q(:); Cb_q(:); Cr_q(:)]) > 32767)
    error('huffman_encode: Quantized coefficient exceeds int16 limit (32767).');
end

% 1. Symbols of every block (table id 1..4, symbol, amplitude value, amplitude bits)
[e1, nY] = channel_events(Y_q,  zigzag_order, 1, 2);
[e2, nC] = channel_events(Cb_q, zigzag_order, 3, 4);
[e3, ~]  = channel_events(Cr_q, zigzag_order, 3, 4);
ev = [e1; e2; e3];
ev_channel = [ones(size(e1, 1), 1); 2 * ones(size(e2, 1), 1); 3 * ones(size(e3, 1), 1)];

% 2. Optimal tables from the symbol counts
nsym = [17, 256, 17, 256];                  % DC sizes 0..16, AC symbols 0..255
tables = cell(1, 4);
for t = 1:4
    counts = accumarray(ev(ev(:, 1) == t, 2) + 1, 1, [nsym(t), 1]);
    tables{t} = huffman_table(counts);
end

% 3. Code value + length of every symbol, amplitude bits appended behind it
clen = zeros(size(ev, 1), 1);
cval = zeros(size(ev, 1), 1);
for t = 1:4
    m = ev(:, 1) == t;
    clen(m) = tables{t}.len(ev(m, 2) + 1);
    cval(m) = tables{t}.code(ev(m, 2) + 1);
end
vals = cval .* 2.^ev(:, 4) + ev(:, 3);
lens = clen + ev(:, 4);
data = pack_bits(vals, lens);

% 4. File
header = [uint8('P14H'), typecast(uint16([original_rows, original_cols, round(optimal_Q * 100)]), 'uint8')];
table_bytes = uint8([]);
for t = 1:4
    table_bytes = [table_bytes, uint8(tables{t}.bits), uint8(tables{t}.huffval)]; %#ok<AGROW>
end
out = [header, table_bytes, typecast(uint32(numel(data)), 'uint8'), data];

fid = fopen(filename, 'w');
if fid == -1
    error('huffman_encode: Could not create file: %s', filename);
end
fwrite(fid, out, 'uint8');
fclose(fid);

ch_bits = accumarray(ev_channel, lens, [3, 1])';
stats = struct( ...
    'file_bytes', numel(out), ...
    'header_bytes', numel(header) + 4, ...
    'table_bytes', numel(table_bytes), ...
    'data_bytes', numel(data), ...
    'y_bits', ch_bits(1), 'cb_bits', ch_bits(2), 'cr_bits', ch_bits(3), ...
    'y_blocks', nY, 'c_blocks', nC, ...
    'symbols', size(ev, 1), ...
    'amplitude_bits', sum(ev(:, 4)), ...
    'code_bits', sum(clen));
end

function [ev, n_blocks] = channel_events(channel, zigzag_order, dc_tab, ac_tab)
% One row per coded symbol: [table, symbol, amplitude value, amplitude bits]
[h, w] = size(channel);
n_blocks = (h / 8) * (w / 8);
ev = zeros(n_blocks * 68, 4);               % worst case: DC + 63 AC + EOB (+ ZRLs fit in the spare)
k = 0;
prev_dc = 0;
for r = 1:8:h
    for c = 1:8:w
        zz = channel(r:r+7, c:c+7);
        zz = zz(zigzag_order);

        d = zz(1) - prev_dc;                % DC: code only the change from the previous block
        prev_dc = zz(1);
        s = nbits(d);
        k = k + 1;
        ev(k, :) = [dc_tab, s, amplitude(d, s), s];

        last = find(zz(2:64) ~= 0, 1, 'last');
        if isempty(last)
            last = 0;
        end
        run = 0;
        for i = 2:last + 1
            v = zz(i);
            if v == 0
                run = run + 1;
                continue;
            end
            while run > 15                  % ZRL: 16 zeros in one symbol
                k = k + 1;
                ev(k, :) = [ac_tab, 240, 0, 0];
                run = run - 16;
            end
            s = nbits(v);
            k = k + 1;
            ev(k, :) = [ac_tab, run * 16 + s, amplitude(v, s), s];
            run = 0;
        end
        if last < 63                        % EOB: the rest of the block is zero
            k = k + 1;
            ev(k, :) = [ac_tab, 0, 0, 0];
        end
    end
end
ev = ev(1:k, :);
end

function s = nbits(v)
if v == 0
    s = 0;
else
    s = floor(log2(abs(v))) + 1;
end
end

function a = amplitude(v, s)
if v >= 0
    a = v;
else
    a = v + 2^s - 1;                        % JPEG: negative values = one's complement
end
end

function bytes = pack_bits(vals, lens)
% Write each value with its own bit length, MSB first, then group into bytes.
lens = lens(:)';
vals = vals(:)';
total = sum(lens);
entry = repelem(1:numel(lens), lens);       % which value every output bit comes from
starts = cumsum(lens) - lens + 1;
pos = (1:total) - starts(entry) + 1;        % 1 = most significant bit of that value
bits = bitget(vals(entry), lens(entry) - pos + 1);
pad = mod(-total, 8);
bits = [bits, ones(1, pad)];                % pad with 1s (as JPEG)
bytes = uint8(reshape(bits, 8, []).' * [128; 64; 32; 16; 8; 4; 2; 1]).';
end
