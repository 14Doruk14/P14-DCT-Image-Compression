function [Y_q, Cb_q, Cr_q, original_rows, original_cols, optimal_Q] = huffman_decode(filename)
% HUFFMAN_DECODE Read a .p14h file (huffman_encode) back to the quantized Y/Cb/Cr blocks.
%   Output matches the input of huffman_encode exactly, so the rest of the
%   group's receiver (apply_inverse_dct, reconstruct_image) is used unchanged.

zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];

fid = fopen(filename, 'r');
if fid == -1
    error('huffman_decode: Could not open file: %s', filename);
end
raw = fread(fid, inf, 'uint8=>uint8')';
fclose(fid);

if numel(raw) < 10 || ~isequal(char(raw(1:4)), 'P14H')
    error('huffman_decode: Not a P14H file.');
end
hdr = double(typecast(raw(5:10), 'uint16'));
original_rows = hdr(1);
original_cols = hdr(2);
optimal_Q = hdr(3) / 100;

% Tables: 16 length counts, then the symbols
p = 11;
nsym = [17, 256, 17, 256];
tables = cell(1, 4);
for t = 1:4
    bits = double(raw(p:p+15));
    n = sum(bits);
    huffval = double(raw(p+16 : p+15+n));
    tables{t} = huffman_table_from_bits(bits, huffval, nsym(t));
    p = p + 16 + n;
end
n_data = double(typecast(raw(p:p+3), 'uint32'));
data = raw(p+4 : p+3+n_data);

% Bit stream -> win(i) = value of the 16 bits starting at bit i (one filter call,
% so every code/amplitude read below is a single lookup)
bits = double(reshape(bitget(repmat(data, 8, 1), repmat((8:-1:1)', 1, numel(data))), 1, []));
bits = [bits, zeros(1, 16)];
win = filter(2.^(0:15), 1, bits);
win = win(16:end);

pad_r = floor(original_rows / 16) * 16;
pad_c = floor(original_cols / 16) * 16;
pos = 1;
[Y_q,  pos] = decode_channel(pad_r,     pad_c,     tables{1}, tables{2}, win, pos, zigzag_order);
[Cb_q, pos] = decode_channel(pad_r / 2, pad_c / 2, tables{3}, tables{4}, win, pos, zigzag_order);
[Cr_q, ~]   = decode_channel(pad_r / 2, pad_c / 2, tables{3}, tables{4}, win, pos, zigzag_order);
end

function [channel, pos] = decode_channel(h, w, dc_tab, ac_tab, win, pos, zigzag_order)
channel = zeros(h, w);
prev_dc = 0;
for r = 1:8:h
    for c = 1:8:w
        zz = zeros(1, 64);

        [s, pos] = read_symbol(dc_tab, win, pos);
        [d, pos] = read_amplitude(s, win, pos);
        prev_dc = prev_dc + d;
        zz(1) = prev_dc;

        k = 2;
        while k <= 64
            [sym, pos] = read_symbol(ac_tab, win, pos);
            if sym == 0                     % EOB
                break;
            elseif sym == 240               % ZRL
                k = k + 16;
                continue;
            end
            k = k + floor(sym / 16);
            [zz(k), pos] = read_amplitude(mod(sym, 16), win, pos);
            k = k + 1;
        end

        blk = zeros(8, 8);
        blk(zigzag_order) = zz;
        channel(r:r+7, c:c+7) = blk;
    end
end
end

function [sym, pos] = read_symbol(tab, win, pos)
i = win(pos) + 1;
l = tab.lut_len(i);
if l == 0
    error('huffman_decode: Invalid Huffman code at bit %d.', pos);
end
sym = tab.lut_sym(i);
pos = pos + l;
end

function [v, pos] = read_amplitude(s, win, pos)
if s == 0
    v = 0;
    return;
end
a = floor(win(pos) / 2^(16 - s));           % first s bits of the window
pos = pos + s;
if a < 2^(s - 1)
    v = a - 2^s + 1;                        % leading 0 bit -> negative value
else
    v = a;
end
end
