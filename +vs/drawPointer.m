function img = drawPointer(img, px, py, a, sp)
% DRAWPOINTER  画像の (px, py) にポインタの光点を不透明度 a で描く
%
%   img = vs.drawPointer(img, 960, 540, 1, vs.pointerSprite(14))
%
%   img は uint8 の RGB 画像。px, py は画素位置 (1 始まり)。画像の外にはみ出す部分は切る。

if a <= 0 || isnan(px), return; end
[h, w, ~] = size(img);
R = (size(sp.alpha, 1) - 1) / 2;
cx = round(px); cy = round(py);
r0 = max(1, cy - R); r1 = min(h, cy + R);
c0 = max(1, cx - R); c1 = min(w, cx + R);
if r0 > r1 || c0 > c1, return; end
A = a * sp.alpha((r0:r1) - cy + R + 1, (c0:c1) - cx + R + 1);
C = sp.rgb((r0:r1) - cy + R + 1, (c0:c1) - cx + R + 1, :);
patch = double(img(r0:r1, c0:c1, :)) / 255;
img(r0:r1, c0:c1, :) = uint8(255 * (patch .* (1 - A) + C .* A));
end
