function [rx_bytes, ch_stats] = channel_sim(tx_bytes, ber, pkt_loss, seed, pkt_bounds)
% CHANNEL_SIM Simulated noisy communication channel for the compact 8x8 block packet stream.
%   [rx_bytes, ch_stats] = channel_sim(tx_bytes, ber, pkt_loss, seed)
%   [rx_bytes, ch_stats] = channel_sim(tx_bytes, ber, pkt_loss, seed, pkt_bounds)
%   pkt_bounds (optional): struct with starts, ends, is_block for any other packet format
%              (e.g. huffman_packetize info); without it the rle_encode format is parsed.
%
%   tx_bytes : uint8 byte stream produced by rle_encode (Meta, Y/Cb/Cr block packets, EOF)
%   ber      : bit error rate, every bit is flipped independently with this probability
%              (binary symmetric channel)
%   pkt_loss : probability that a Y/Cb/Cr block packet is dropped completely (erasure channel,
%              e.g. a lost radio frame / network packet). The receiver then has a gap in the stream.
%   seed     : optional RNG seed for repeatable trials
%
%   Assumption: the Meta and EOF control packets (16 bytes in total) are sent over a protected
%   link (e.g. repeated / strong FEC), so they are neither dropped nor corrupted. Without the
%   Meta packet the receiver cannot know the image size and Q, so no decoding is possible at all.

if nargin >= 4 && ~isempty(seed)
    rng(seed);
end
tx_bytes = uint8(tx_bytes(:)');
n = numel(tx_bytes);

% 1. Packet boundaries: given, or parsed from the rle_encode stream
%    (5-byte header + 2*L payload + 1-byte checksum)
if nargin >= 5 && ~isempty(pkt_bounds)
    starts = pkt_bounds.starts(:)';
    ends = pkt_bounds.ends(:)';
    is_block = logical(pkt_bounds.is_block(:)');
else
    starts = zeros(1, 0);
    types  = zeros(1, 0);
    cursor = 1;
    while cursor + 5 <= n
        L = double(tx_bytes(cursor + 4));
        starts(end + 1) = cursor; %#ok<AGROW>
        types(end + 1)  = floor(double(tx_bytes(cursor + 1)) / 16); %#ok<AGROW>
        cursor = cursor + 5 + 2 * L + 1;
    end
    ends = [starts(2:end) - 1, n];
    is_block = types >= 1 & types <= 3;
end

% 2. Packet erasures: drop whole Y/Cb/Cr packets
dropped = is_block & (rand(1, numel(starts)) < pkt_loss);
keep = true(1, n);
for k = find(dropped)
    keep(starts(k):ends(k)) = false;
end

% Protected bytes (Meta + EOF) are marked before the stream shrinks
protected = false(1, n);
for k = find(~is_block)
    protected(starts(k):ends(k)) = true;
end
rx_bytes  = tx_bytes(keep);
protected = protected(keep);

% 3. Bit errors on the remaining unprotected bytes (BSC)
bits = rand(8, numel(rx_bytes)) < ber;   % one column per byte, one row per bit
bits(:, protected) = false;
flip_mask = uint8(sum(double(bits) .* (2 .^ (0:7))', 1));
rx_bytes = bitxor(rx_bytes, flip_mask);

ch_stats = struct( ...
    'tx_bytes', n, ...
    'rx_bytes', numel(rx_bytes), ...
    'tx_packets', numel(starts), ...
    'dropped_packets', nnz(dropped), ...
    'flipped_bits', nnz(bits), ...
    'corrupted_bytes', nnz(flip_mask));
end
