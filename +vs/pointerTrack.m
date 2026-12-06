function P = pointerTrack(ev, durF, fps, moveSec, fadeSec)
% POINTERTRACK  ポインタのイベントから、フレームごとの位置・矩形・不透明度を求める
%
%   P = vs.pointerTrack(clip.pointer, clip.dur, 30)
%   P = vs.pointerTrack(ev, durF, fps, moveSec, fadeSec)
%
%   P : durF×7 の [x y a x0 y0 x1 y1]
%       x, y   … 指す点 (ページ比率)。光点・矢印の位置
%       a      … 不透明度 (0〜1)
%       x0..y1 … 指す語の外接矩形 (ページ比率)。輪・下線・スポットライトの大きさ
%   - イベントの時刻に現れ、hold 秒後に消える (次のイベントが先に来ればそこへ移動)
%   - 表示中に次のイベントが来たら moveSec 秒かけてなめらかに移動する (既定 0.3 秒)
%   - 現れる・消えるときは fadeSec 秒でフェードする (既定 0.15 秒)
%   ev に box がなければ、点のまわりの小さな正方形を矩形とする。

arguments
    ev, durF, fps
    moveSec = 0.3
    fadeSec = 0.15
end

P = [nan(durF, 2), zeros(durF, 1), nan(durF, 4)];
n = numel(ev);
if n == 0, return; end
t = ((1:durF)' - 1) / fps;
visible = ~isnan([ev.x]);
endT = [ev.t] + [ev.hold];
V = zeros(n, 6);                                  % [x y x0 y0 x1 y1]
for i = 1:n
    b = [ev(i).x - 0.03, ev(i).y - 0.03, ev(i).x + 0.03, ev(i).y + 0.03];
    if isfield(ev, "box") && ~isnan(ev(i).box(1)), b = ev(i).box; end
    V(i, :) = [ev(i).x, ev(i).y, b];
end
for i = 1:n
    if ~visible(i), continue; end
    t0 = ev(i).t;
    t1 = endT(i);
    contNext = i < n && visible(i + 1) && ev(i + 1).t <= t1;   % 表示したまま次へ移る
    if i < n, t1 = min(t1, ev(i + 1).t); end
    contPrev = i > 1 && visible(i - 1) && ev(i).t <= endT(i - 1);
    f = find(t >= t0 & t < t1);
    if isempty(f), continue; end
    tf = t(f);
    X = repmat(V(i, :), numel(tf), 1);
    if contPrev                                   % 前の位置から移動
        s = min(1, (tf - t0) / moveSec);
        s = s .* s .* (3 - 2 * s);                % smoothstep
        X = V(i-1, :) + (V(i, :) - V(i-1, :)) .* s;
        a = ones(size(tf));
    else
        a = min(1, (tf - t0) / fadeSec + 1 / (fps * fadeSec));
    end
    if ~contNext
        a = min(a, (t1 - tf) / fadeSec);
    end
    P(f, :) = [X(:, 1:2), max(0, min(1, a)), X(:, 3:6)];
end
end
