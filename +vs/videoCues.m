function [shown, hasVideo, msgs] = videoCues(U, R, ctx, cfg)
% VIDEOCUES  文 (vs.transcriptUnits) ごとに、話していたとき録画の画面に映っていたスライドを求める
%
%   [shown, hasVideo, msgs] = vs.videoCues(U, R, ctx, cfg)
%
%   shown    : 文 × スライド。映っていたスライドは 1、映っていなければ 3 分以内の直前のスライドを 0.5
%   hasVideo : 文ごとに、その録音に録画 (同じフォルダの mp4 / mov。1 本だけのとき) があったか
%   録画は vs.videoSlides で読み取る (結果は <cfg.outDir>/video にキャッシュ)。

n = numel(ctx.imgs);
shown = zeros(height(U), n); hasVideo = false(height(U), 1); msgs = strings(0, 1);
for r = 1:height(R)
    v = siblingVideo(R.media(r));
    if v == "", continue; end
    try
        [scenes, vm] = vs.videoSlides(v, ctx, cfg, fullfile(cfg.outDir, "video"));
    catch e
        msgs(end+1, 1) = vs.tr("録画を使えませんでした: ") + e.message; %#ok<AGROW>
        continue
    end
    if vm ~= "", msgs(end+1, 1) = vm; end %#ok<AGROW>
    i = find(U.src == r);
    shown(i, :) = shownMatrix((U.start(i) + U.end(i)) / 2, scenes, n);
    hasVideo(i) = true;
end
end

function v = siblingVideo(media)
% 録音と同じ録画 (Zoom の audio….m4a と video….mp4 など)。録音そのものが動画ならそれ
[f, ~, e] = fileparts(media);
v = "";
if ismember(lower(e), [".mp4", ".mov"]), v = string(media); return; end
d = [dir(fullfile(f, "*.mp4")); dir(fullfile(f, "*.mov"))];
if isscalar(d), v = string(fullfile(d(1).folder, d(1).name)); end   % 同じフォルダに 1 本だけのとき
end

function S = shownMatrix(t, scenes, n)
% 文の時刻 t に映っていたスライドを 1、映っていなければ 3 分以内の直前のスライドを 0.5 にする
S = zeros(numel(t), n);
sc = sortrows(scenes, "start");
for i = 1:numel(t)
    j = find(sc.start <= t(i), 1, "last");
    if isempty(j), continue; end
    if t(i) < sc.end(j) && sc.slide(j) > 0, S(i, sc.slide(j)) = 1; continue; end
    p = find(sc.slide(1:j) > 0 & sc.end(1:j) <= t(i), 1, "last");
    if ~isempty(p) && t(i) - sc.end(p) <= 180, S(i, sc.slide(p)) = 0.5; end
end
end
