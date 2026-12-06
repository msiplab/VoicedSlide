function sp = pointerSprite(radius, color)
% POINTERSPRITE  レーザーポインタの光点の画像 (色と不透明度) を作る
%
%   sp = vs.pointerSprite(14)               % 半径 14 px の赤い光点
%   sp = vs.pointerSprite(14, [1 0.1 0.1])
%
%   sp.rgb   : h×w×3 (double, 0〜1)
%   sp.alpha : h×w   (double, 0〜1)
%   中心から radius*0.6 までが芯、その外側に radius*2.5 まで淡い光が広がる。

arguments
    radius double = 14
    color  double = [1 0.12 0.08]
end

R = ceil(radius * 2.5);
[X, Y] = meshgrid(-R:R);
d = hypot(X, Y) / radius;
core = min(1, max(0, (0.6 - d) / 0.12 + 0.5));            % 縁をなめらかにした芯
glow = 0.55 * exp(-(d / 1.1).^2);
sp.alpha = max(core, glow);
hi = exp(-(d / 0.3).^2);                                   % 中心を白っぽく
sp.rgb = reshape(color, 1, 1, 3) .* (1 - 0.6 * hi) + 0.6 * hi;
end
