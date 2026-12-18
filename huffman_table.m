function tbl = huffman_table(counts)
% HUFFMAN_TABLE Optimal canonical Huffman table from symbol counts (JPEG DHT style).
%   counts(k) = how many times symbol (k-1) occurs.
%   tbl.bits    : 1x16, number of codes of each length 1..16
%   tbl.huffval : symbols sorted by (code length, symbol value)  -> stored in the file
%   tbl.len     : per-symbol code length (0 = unused), index = symbol + 1
%   tbl.code    : per-symbol canonical code value,     index = symbol + 1
% Only bits + huffval are transmitted; the receiver rebuilds len/code with
% huffman_table_from_bits (canonical codes are fully defined by the lengths).

counts = double(counts(:)');
nsym = numel(counts);
used = find(counts > 0);
lens = zeros(1, nsym);

if numel(used) == 1
    lens(used) = 1;                         % a single symbol still needs a 1-bit code
elseif numel(used) > 1
    c = counts;
    while true
        lens(:) = 0;
        lens(used) = huffman_lengths(c(used));
        if max(lens) <= 16
            break;                          % JPEG limit: codes at most 16 bits
        end
        c(used) = ceil(c(used) / 2);        % flatten the statistics until the codes fit
    end
end

bits = zeros(1, 16);
for l = 1:16
    bits(l) = sum(lens == l);
end
[~, order] = sortrows([lens(used)', used']);
huffval = used(order) - 1;

tbl = huffman_table_from_bits(bits, huffval, nsym);
end

function L = huffman_lengths(w)
% Classic Huffman: repeatedly merge the two lightest nodes; every merge adds
% one bit to the code length of all leaves below the merged node.
n = numel(w);
L = zeros(1, n);
groups = num2cell(1:n);
weights = w;
while numel(weights) > 1
    [~, ord] = sort(weights);
    a = ord(1);
    b = ord(2);
    merged = [groups{a}, groups{b}];
    L(merged) = L(merged) + 1;
    weights(a) = weights(a) + weights(b);
    groups{a} = merged;
    weights(b) = [];
    groups(b) = [];
end
end
