function [tx, info] = huffman_packetize(Y_q, Cb_q, Cr_q, original_rows, original_cols, optimal_Q, blocks_per_packet)
% HUFFMAN_PACKETIZE Huffman-coded stream split into independent packets (restart intervals).
%   Same entropy coding as huffman_encode (DPCM DC, (run,size) AC, 4 per-image tables), but:
%     - every packet carries N = blocks_per_packet consecutive blocks of ONE channel,
%     - the DC prediction restarts from 0 at the first block of every packet,
%     - every packet is byte-aligned and protected by a CRC-16,
%   so any packet can be decoded on its own: a lost or corrupted packet costs only its N blocks.
%   Small N = robust but more header bytes; large N = small stream but a loss costs more blocks.
%
% Packet formats (little-endian):
%   Meta : 0xAA | 0 | uint16 len | payload | uint16 CRC
%          payload = uint16 rows, cols, round(Q*100), N | 4 x [16 length counts | symbols]
%   Block: 0xAA | type (1=Y 2=Cb 3=Cr) | uint16 first block | uint16 block count | uint16 len
%          | Huffman bits (len bytes, padded with 1s) | uint16 CRC        -> 10 bytes of framing
%   CRC-16/CCITT over everything between the sync byte and the CRC.
%
%   info.starts / info.ends / info.is_block: packet boundaries, for channel_sim.

N = blocks_per_packet;
if N < 1 || N > 65535 || N ~= floor(N)
    error('huffman_packetize: blocks_per_packet must be an integer in 1..65535.');
end
if any(abs([Y_q(:); Cb_q(:); Cr_q(:)]) > 32767)
    error('huffman_packetize: Quantized coefficient exceeds int16 limit (32767).');
end
zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];

% 1. Symbols with restart, tables from all of them
chans = {Y_q, Cb_q, Cr_q};
tab_of = [1 2; 3 4; 3 4];                    % [DC table, AC table] of Y, Cb, Cr
ev = cell(1, 3);
blk = cell(1, 3);
nb = zeros(1, 3);
for ch = 1:3
    [ev{ch}, blk{ch}, nb(ch)] = channel_events(chans{ch}, zigzag_order, tab_of(ch, 1), tab_of(ch, 2), N);
end
all_ev = vertcat(ev{:});
nsym = [17, 256, 17, 256];
tables = cell(1, 4);
for t = 1:4
    tables{t} = huffman_table(accumarray(all_ev(all_ev(:, 1) == t, 2) + 1, 1, [nsym(t), 1]));
end

% 2. Meta packet
table_bytes = uint8([]);
for t = 1:4
    table_bytes = [table_bytes, uint8(tables{t}.bits), uint8(tables{t}.huffval)]; %#ok<AGROW>
end
meta_payload = [typecast(uint16([original_rows, original_cols, round(optimal_Q * 100), N]), 'uint8'), table_bytes];
packets = {frame([uint8(0), u16(numel(meta_payload)), meta_payload])};
is_block = false;

% 3. Block packets: N blocks each, channel by channel
for ch = 1:3
    e = ev{ch};
    m = e(:, 1);
    clen = zeros(size(m));
    cval = zeros(size(m));
    for t = unique(m)'
        k = m == t;
        clen(k) = tables{t}.len(e(k, 2) + 1);
        cval(k) = tables{t}.code(e(k, 2) + 1);
    end
    vals = cval .* 2.^e(:, 4) + e(:, 3);
    lens = clen + e(:, 4);

    n_pk = ceil(nb(ch) / N);
    pk_of_event = floor((blk{ch} - 1) / N) + 1;
    last_event = cumsum(accumarray(pk_of_event, 1, [n_pk, 1]));
    first_event = [1; last_event(1:end - 1) + 1];
    for p = 1:n_pk
        idx = first_event(p):last_event(p);
        payload = pack_bits(vals(idx), lens(idx));
        if numel(payload) > 65535
            error('huffman_packetize: Packet too large; use fewer blocks per packet.');
        end
        first = (p - 1) * N + 1;
        count = min(N, nb(ch) - first + 1);
        packets{end + 1} = frame([uint8(ch), u16(first), u16(count), u16(numel(payload)), payload]); %#ok<AGROW>
        is_block(end + 1) = true; %#ok<AGROW>
    end
end

sizes = cellfun(@numel, packets);
tx = [packets{:}];
ends = cumsum(sizes);
info = struct( ...
    'total_bytes', numel(tx), ...
    'packets', numel(packets), ...
    'block_packets', nnz(is_block), ...
    'meta_bytes', sizes(1), ...
    'framing_bytes', 10 * nnz(is_block), ...
    'starts', ends - sizes + 1, ...
    'ends', ends, ...
    'is_block', is_block);
end

function b = u16(v)
b = typecast(uint16(v), 'uint8');
end

function pkt = frame(body)
% sync byte + body + CRC-16 of the body
pkt = [uint8(170), body, u16(crc16_ccitt(body))];
end

function [ev, ev_blk, n_blocks] = channel_events(channel, zigzag_order, dc_tab, ac_tab, N)
% One row per coded symbol: [table, symbol, amplitude value, amplitude bits];
% ev_blk = block index of each symbol. DC prediction restarts every N blocks.
[h, w] = size(channel);
n_blocks = (h / 8) * (w / 8);
ev = zeros(n_blocks * 68, 4);
ev_blk = zeros(n_blocks * 68, 1);
k = 0;
b = 0;
prev_dc = 0;
for r = 1:8:h
    for c = 1:8:w
        b = b + 1;
        if mod(b - 1, N) == 0
            prev_dc = 0;                    % restart: packet decodable on its own
        end
        zz = channel(r:r+7, c:c+7);
        zz = zz(zigzag_order);
        k0 = k;

        d = zz(1) - prev_dc;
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
            while run > 15
                k = k + 1;
                ev(k, :) = [ac_tab, 240, 0, 0];
                run = run - 16;
            end
            s = nbits(v);
            k = k + 1;
            ev(k, :) = [ac_tab, run * 16 + s, amplitude(v, s), s];
            run = 0;
        end
        if last < 63
            k = k + 1;
            ev(k, :) = [ac_tab, 0, 0, 0];
        end
        ev_blk(k0 + 1:k) = b;
    end
end
ev = ev(1:k, :);
ev_blk = ev_blk(1:k);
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
    a = v + 2^s - 1;
end
end

function bytes = pack_bits(vals, lens)
lens = lens(:)';
vals = vals(:)';
total = sum(lens);
entry = repelem(1:numel(lens), lens);
starts = cumsum(lens) - lens + 1;
pos = (1:total) - starts(entry) + 1;
bits = bitget(vals(entry), lens(entry) - pos + 1);
bits = [bits, ones(1, mod(-total, 8))];
bytes = uint8(reshape(bits, 8, []).' * [128; 64; 32; 16; 8; 4; 2; 1]).';
end
