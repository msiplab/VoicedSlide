function L = pointerLayer(st, cfg, H, W)
% POINTERLAYER  1 フレーム分のポインタの絵 (色と不透明度) を、必要な範囲だけ作る
%
%   L = vs.pointerLayer(st, cfg, 1080, 1920)
%
%   st  : px, py (指す点の画素位置), box ([x0 y0 x1 y1] 画素), a (不透明度)
%   cfg : pointerShape ("dot" / "ring" / "underline" / "arrow" / "spotlight"),
%         pointerColor (vs.pointerColor の名前), pointerSize (1080p での大きさ)
%   L   : rows, cols (画像の中の範囲), rgb (h×w×3 または 1×1×3, 0〜1), alpha (h×w, 0〜1。st.a を掛けたもの)
%         描く範囲が画像の外なら rows が空になる。
%
%   dot       … 光点 (vs.pointerSprite)
%   ring      … 語を囲む楕円の線
%   underline … 語の下半分にかかる半透明の帯 (蛍光ペン)
%   arrow     … 右下から語の下を指す矢印
%   spotlight … 画面を暗くし、語のまわりだけ明るく残す

s = cfg.pointerSize * H / 1080;                    % 大きさの基準 (画素)
color = vs.pointerColor(cfg.pointerColor);
b = st.box;
cx = (b(1) + b(3)) / 2; cy = (b(2) + b(4)) / 2;
switch cfg.pointerShape
    case "dot"                                     % 芯 + 淡い光 + 白っぽい中心 (vs.pointerSprite と同じ)
        R = ceil(2.5 * s);
        [rows, cols, X, Y] = patch(st.px - R, st.py - R, st.px + R, st.py + R, H, W);
        d = hypot(X - st.px, Y - st.py) / s;
        A = max(clamp((0.6 - d) / 0.12 + 0.5), 0.55 * exp(-(d / 1.1) .^ 2));
        hi = exp(-(d / 0.3) .^ 2);
        C = reshape(color, 1, 1, 3) .* (1 - 0.6 * hi) + 0.6 * hi;
        L = finish(rows, cols, C, A, st.a);
        return
    case "ring"
        pad = 0.6 * s; th = 0.32 * s;
        rx = (b(3) - b(1)) / 2 + pad; ry = (b(4) - b(2)) / 2 + pad;
        [rows, cols, X, Y] = patch(cx - rx - th, cy - ry - th, cx + rx + th, cy + ry + th, H, W);
        e = ellipseDist(X - cx, Y - cy, rx, ry);
        A = clamp(th / 2 - abs(e) + 0.5);
    case "underline"
        x0 = b(1) - 0.15 * s; x1 = b(3) + 0.15 * s;
        y0 = b(2) + 0.55 * (b(4) - b(2)); y1 = b(4) + 0.2 * s;
        [rows, cols, X, Y] = patch(x0 - 1, y0 - 1, x1 + 1, y1 + 1, H, W);
        A = 0.4 * clamp(min(min(X - x0, x1 - X), min(Y - y0, y1 - Y)) + 0.5);
    case "arrow"
        u = [1 1] / sqrt(2);                       % 先端から尾へ (右下)
        v = [-u(2), u(1)];
        hl = 1.8 * s; hw = 0.9 * s; sw = 0.28 * s; len = 5 * s;
        q = [0 0; hl hw; hl sw; len sw; len -sw; hl -sw; hl -hw];   % [軸方向, 垂直方向]
        pts = [st.px st.py] + q(:, 1) .* u + q(:, 2) .* v;
        [rows, cols] = patch(min(pts(:, 1)) - 2, min(pts(:, 2)) - 2, max(pts(:, 1)) + 2, max(pts(:, 2)) + 2, H, W);
        A = [];
        if ~isempty(rows)
            k = 4;                                 % 4 倍で描いて縮める (縁をなめらかに)
            m = poly2mask((pts(:, 1) - cols(1) + 0.5) * k + 0.5, (pts(:, 2) - rows(1) + 0.5) * k + 0.5, ...
                numel(rows) * k, numel(cols) * k);
            A = squeeze(mean(mean(reshape(double(m), k, numel(rows), k, numel(cols)), 1), 3));
        end
    case "spotlight"
        rx = (b(3) - b(1)) / 2 + 1.2 * s; ry = (b(4) - b(2)) / 2 + 1.2 * s; f = 0.8 * s;
        rows = 1:H; cols = 1:W;
        [X, Y] = meshgrid(1:4:W + 3, 1:4:H + 3);   % 1/4 の解像度で計算して拡大する (なめらかなので十分)
        inside = clamp(0.5 - ellipseDist(X - cx, Y - cy, rx, ry) / f);
        inside = imresize(inside, 4, "bilinear");
        A = 0.55 * (1 - inside(1:H, 1:W));
        color = [0 0 0];
    otherwise
        error(vs.tr("未知のポインタの形です: %s"), cfg.pointerShape);
end
C = reshape(color, 1, 1, 3);                       % 1 色なので 1×1×3 のまま (合成時に拡張される)
L = finish(rows, cols, C, A, st.a);
end

function [rows, cols, X, Y] = patch(x0, y0, x1, y1, H, W)
% 画像に収まる範囲の行・列と、その画素の座標
rows = max(1, floor(y0)):min(H, ceil(y1));
cols = max(1, floor(x0)):min(W, ceil(x1));
[X, Y] = meshgrid(cols, rows);
end

function e = ellipseDist(dx, dy, rx, ry)
% 楕円 (半径 rx, ry) までのおよその距離 (画素)。外が正、内が負
d = sqrt((dx / rx) .^ 2 + (dy / ry) .^ 2);
g = sqrt((dx / rx ^ 2) .^ 2 + (dy / ry ^ 2) .^ 2) ./ max(d, eps);
e = (d - 1) ./ max(g, eps);
end

function v = clamp(v)
v = min(1, max(0, v));
end

function L = finish(rows, cols, C, A, a)
if isempty(rows) || isempty(cols) || isempty(A)
    L = struct(rows=[], cols=[], rgb=[], alpha=[]);
else
    L = struct(rows=rows, cols=cols, rgb=C, alpha=a * A);
end
end
