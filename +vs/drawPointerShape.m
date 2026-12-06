function img = drawPointerShape(img, st, cfg)
% DRAWPOINTERSHAPE  画像にポインタ (cfg.pointerShape の形・cfg.pointerColor の色) を重ねる
%
%   img = vs.drawPointerShape(img, st, cfg)
%   st: px, py (指す点の画素位置), box ([x0 y0 x1 y1] 画素), a (不透明度)。vs.pointerLayer を参照

if st.a <= 0 || isnan(st.px), return; end
[H, W, ~] = size(img);
L = vs.pointerLayer(st, cfg, H, W);
if isempty(L.rows), return; end
p = single(img(L.rows, L.cols, :));
A = single(L.alpha);
img(L.rows, L.cols, :) = uint8(p .* (1 - A) + single(255 * L.rgb) .* A);
end
