function c = crc16_ccitt(bytes)
% CRC16_CCITT CRC-16/CCITT-FALSE (polynomial 0x1021, initial value 0xFFFF) of a byte vector.
%   Detects every 1- and 2-bit error and every burst up to 16 bits in a packet; the 1-byte
%   mod-255 checksum of the group's packets misses some of these (see run_channel_test).
persistent T
if isempty(T)
    T = zeros(1, 256);
    for v = 0:255
        r = v * 256;
        for k = 1:8
            if r >= 32768
                r = bitxor(mod(r * 2, 65536), 4129);   % 0x1021
            else
                r = mod(r * 2, 65536);
            end
        end
        T(v + 1) = r;
    end
end
c = 65535;
bytes = double(bytes);
for k = 1:numel(bytes)
    i = bitxor(floor(c / 256), bytes(k));
    c = bitxor(mod(c * 256, 65536), T(i + 1));
end
end
