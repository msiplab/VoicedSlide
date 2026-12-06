function Q = toPixels(P, cb)
% TOPIXELS  vs.pointerTrack の結果 (ページ比率) を画素位置にする
%
%   Q = vs.toPixels(P, cb)    % cb: slc.contentBox の [x0 y0 w h]
%   Q : N×6 の [px py x0 y0 x1 y1] (画素)

X = P(:, [1 4 6]);  Y = P(:, [2 5 7]);
X = cb(1) + X * cb(3);  Y = cb(2) + Y * cb(4);
Q = [X(:, 1), Y(:, 1), X(:, 2), Y(:, 2), X(:, 3), Y(:, 3)];
end
