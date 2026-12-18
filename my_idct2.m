function f = my_idct2(block)
% MY_IDCT2 Manual 2D Inverse Discrete Cosine Transform (Type-II, orthonormal)
%   Computes f = C' * block * C without using MATLAB's built-in idct2().
%   Because the DCT basis matrix C is orthonormal, C^(-1) = C'.

persistent C_cache N_cache

[M, N] = size(block);
if M ~= N
    error('my_idct2 expects a square block (e.g., 8x8).');
end

if isempty(C_cache) || N_cache ~= N
    C = zeros(N, N);
    for u = 0:(N - 1)
        if u == 0
            alpha = sqrt(1 / N);
        else
            alpha = sqrt(2 / N);
        end
        for x = 0:(N - 1)
            C(u + 1, x + 1) = alpha * cos((pi * (2 * x + 1) * u) / (2 * N));
        end
    end
    C_cache = C;
    N_cache = N;
end

f = C_cache' * double(block) * C_cache;
end
