function out = conceal_blocks(chan, lost_vec, method)
% CONCEAL_BLOCKS Error concealment: fills 8x8 blocks that were lost in the channel.
%   out = conceal_blocks(chan, lost_vec, method)
%   chan     : one reconstructed channel in the spatial domain (Y, Cb or Cr after the IDCT)
%   lost_vec : logical vector of lost blocks (decode_rle_robust 'lost' field, row-by-row order)
%   method   : 'none'   -> leave the block as decoded (all coefficients 0: black/coloured hole)
%              'dc'     -> flat block = mean brightness of the received 4-neighbour blocks
%              'interp' -> every pixel interpolated from the edge pixels of the received
%                          neighbour blocks above / below / left / right (inverse distance weights)
%   A lost block whose 4 neighbours are all lost gets the mean of all received pixels.

out = chan;
if ~any(lost_vec) || strcmpi(method, 'none')
    return;
end

[h, w] = size(chan);
nbr = h / 8;
nbc = w / 8;
lost = reshape(logical(lost_vec), nbc, nbr)';   % lost(br, bc): block row / column

recv_mask = logical(kron(~lost, ones(8)));
fallback = mean(chan(recv_mask));
if isnan(fallback)
    fallback = 0.5;
end

[jj, ii] = meshgrid(1:8, 1:8);                  % pixel column / row inside a block

for br = 1:nbr
    for bc = 1:nbc
        if ~lost(br, bc)
            continue;
        end
        r0 = (br - 1) * 8;
        c0 = (bc - 1) * 8;

        switch lower(method)
            case 'dc'
                vals = [];
                if br > 1   && ~lost(br - 1, bc), vals(end + 1) = mean2(chan(r0 - 7:r0, c0 + 1:c0 + 8)); end %#ok<AGROW>
                if br < nbr && ~lost(br + 1, bc), vals(end + 1) = mean2(chan(r0 + 9:r0 + 16, c0 + 1:c0 + 8)); end %#ok<AGROW>
                if bc > 1   && ~lost(br, bc - 1), vals(end + 1) = mean2(chan(r0 + 1:r0 + 8, c0 - 7:c0)); end %#ok<AGROW>
                if bc < nbc && ~lost(br, bc + 1), vals(end + 1) = mean2(chan(r0 + 1:r0 + 8, c0 + 9:c0 + 16)); end %#ok<AGROW>
                if isempty(vals)
                    blk = fallback * ones(8);
                else
                    blk = mean(vals) * ones(8);
                end

            case 'interp'
                num = zeros(8);
                den = zeros(8);
                if br > 1 && ~lost(br - 1, bc)       % row of pixels just above the block
                    wgt = 1 ./ ii;
                    num = num + wgt .* repmat(chan(r0, c0 + 1:c0 + 8), 8, 1);
                    den = den + wgt;
                end
                if br < nbr && ~lost(br + 1, bc)     % row just below
                    wgt = 1 ./ (9 - ii);
                    num = num + wgt .* repmat(chan(r0 + 9, c0 + 1:c0 + 8), 8, 1);
                    den = den + wgt;
                end
                if bc > 1 && ~lost(br, bc - 1)       % column just left
                    wgt = 1 ./ jj;
                    num = num + wgt .* repmat(chan(r0 + 1:r0 + 8, c0), 1, 8);
                    den = den + wgt;
                end
                if bc < nbc && ~lost(br, bc + 1)     % column just right
                    wgt = 1 ./ (9 - jj);
                    num = num + wgt .* repmat(chan(r0 + 1:r0 + 8, c0 + 9), 1, 8);
                    den = den + wgt;
                end
                if any(den(:) > 0)
                    blk = num ./ den;
                else
                    blk = fallback * ones(8);
                end

            otherwise
                error('conceal_blocks: Unknown method "%s" (use none, dc or interp).', method);
        end
        out(r0 + 1:r0 + 8, c0 + 1:c0 + 8) = blk;
    end
end
end
