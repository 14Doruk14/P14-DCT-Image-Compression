function tbl = huffman_table_from_bits(bits, huffval, nsym)
% HUFFMAN_TABLE_FROM_BITS Rebuild canonical codes from (bits, huffval).
%   Used by both sides, so encoder and decoder always agree on every code.
%   Canonical rule: codes of the same length are consecutive integers; moving
%   to a longer length appends zeros (shift left).
%   tbl.lut_sym / tbl.lut_len: 65536-entry lookup indexed by the next 16 bits
%   of the stream (+1), giving the decoded symbol and its code length.

bits = double(bits(:)');
huffval = double(huffval(:)');
lens_sorted = repelem(1:16, bits);

len  = zeros(1, nsym);
code = zeros(1, nsym);
lut_sym = zeros(1, 65536);
lut_len = zeros(1, 65536);

c = 0;
for k = 1:numel(huffval)
    l = lens_sorted(k);
    if k > 1
        c = (c + 1) * 2^(l - lens_sorted(k - 1));
    end
    s = huffval(k) + 1;
    len(s)  = l;
    code(s) = c;
    span = 2^(16 - l);                      % all 16-bit windows that start with this code
    lut_sym(c * span + 1 : (c + 1) * span) = huffval(k);
    lut_len(c * span + 1 : (c + 1) * span) = l;
end

tbl = struct('bits', bits, 'huffval', huffval, 'len', len, 'code', code, ...
    'lut_sym', lut_sym, 'lut_len', lut_len);
end
