function export_payload(bitstream, filename)
% EXPORT_PAYLOAD Writes the compact 8x8 block packetized byte stream (.bin) to disk

if ~isa(bitstream, 'uint8')
    if any(~isfinite(bitstream)) || any(bitstream < 0) || any(bitstream > 255) || any(bitstream ~= floor(bitstream))
        error('export_payload: Bitstream must contain valid byte values in [0, 255].');
    end
    bitstream = uint8(bitstream);
end

fileID = fopen(filename, 'w');
if fileID == -1
    error('Could not create file: %s. Please check permissions.', filename);
end

fwrite(fileID, bitstream, 'uint8');
fclose(fileID);

finfo = dir(filename);
fprintf('--- Stage 1 & 2 Completed ---\n');
fprintf('Compact 8x8 block packet stream exported: %s (%d bytes / %.2f KB)\n', ...
    filename, finfo.bytes, finfo.bytes / 1024);
end
