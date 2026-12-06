function [refs, msgs, sec] = lectureBySlide(cfg, ctx, S)
% LECTUREBYSLIDE  過去の講義で、各スライドについて講師が話した内容 (文字起こし) を集める
%
%   [refs, msgs, sec] = vs.lectureBySlide(cfg, ctx, S)
%
%   refs : スライドごとの、講師が話した文を時間の順につないだもの (string 列ベクトル。なければ "")
%   sec  : スライドごとの、その文を話していた時間の合計 (秒)
%   録画 (画面共有) があれば、そのスライドが映っていた間 (と、映っていなくなって 3 分以内) の文を使う
%   (vs.videoCues)。録画がなければ、言葉の重なりでの割り当て (vs.arrangeSegments) の文を使う。
%   vs.generateScript の "rewrite" (講義の内容から書き直す) の材料にする。

arguments
    cfg struct
    ctx struct
    S table
end
paths = strtrim(split(cfg.recordings, ";")); paths = paths(strlength(paths) > 0);
if isempty(paths), error(vs.tr("録音が指定されていません (「自動生成」タブの「録音」)。")); end
[R, msgs] = vs.findRecordings(paths, fullfile(cfg.outDir, "transcripts"));
if height(R) == 0, error(vs.tr("録音と文字起こしの組が見つかりません。")); end
U = vs.transcriptUnits(R);
n = numel(ctx.imgs);
refs = strings(n, 1); sec = zeros(n, 1);
[shown, hasVideo, vm] = vs.videoCues(U, R, ctx, cfg);
msgs = [msgs; vm(:)];
if any(hasVideo)
    [~, slide] = max(shown, [], 2);
    slide(~any(shown > 0, 2)) = 0;
    msgs(end+1, 1) = sprintf(vs.tr("録画から、%d 枚のスライドについて講師の説明を集めました (文 %d / %d)。"), ...
        numel(unique(slide(slide > 0))), nnz(slide > 0), height(U));
else
    st = strings(n, 1);
    for k = 1:n
        [t, b] = slc.slideText(ctx, k);
        st(k) = join([t; b(:); slc.parseMarkers(S.text(min(k, height(S))))], " ");
    end
    [~, info] = vs.arrangeSegments(U, R, st, maxSec=Inf);
    slide = info.unit;
    msgs(end+1, 1) = vs.tr("録画がないので、言葉の重なりで講師の説明を集めました (外れることがあります)。");
end
[~, o] = sortrows([U.src, U.start]);
for k = 1:n
    i = o(slide(o) == k);
    if isempty(i), continue; end
    sep = ""; if all(char(join(U.text(i), "")) < 128), sep = " "; end
    refs(k) = join(U.text(i), sep);
    sec(k) = sum(U.end(i) - U.start(i));
end
end
