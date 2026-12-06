function [mix, exact] = previewMix(y, k, row, cfg, opts)
% PREVIEWMIX  1 枚の試聴に、動画と同じ前後の無音・効果音・BGM を付ける
%
%   [mix, exact] = vs.previewMix(y, k, row, cfg, Words=, TextLength=, MarkPos=, Sounds=, Clicks=, Clips=)
%
%   y     : スライド k の声 (話速を掛けた後)
%   row   : セリフの表の k 行目 (padBefore・padAfter)
%   Words, TextLength : 語の時刻 [文字位置 秒] と読む文の長さ (印の時刻。slc.markTime)
%   MarkPos : ポインタの印の位置 ([*-] を除く)。Clicks (吹き込みのクリックの秒) があればそちらを使う
%   Sounds  : セリフの効果音の印 (pos, name。読み替えた文の位置)
%   Clips   : 前に作ったタイムライン (vs.makeTimeline)。あれば BGM をこのスライドの位置から鳴らす
%   exact   : BGM の位置がタイムラインから分かったか (false なら曲の始めから)
%   ポインタの効果音は、ポインタのモードが "off" でなければ印の時刻に鳴らす (語が見つかるかは確かめない)。

arguments
    y, k, row, cfg
    opts.Words = zeros(0, 2)
    opts.TextLength = 0
    opts.MarkPos = zeros(1, 0)
    opts.Sounds = struct(pos={}, name={})
    opts.Clicks = zeros(0, 1)
    opts.Clips = []
end

fs = cfg.sampleRate;
speechSec = numel(y) / fs;
pb = pick(row.padBefore, cfg.padBefore);
[y, durF, speech] = vs.padSpeech(y, pb, pick(row.padAfter, cfg.padAfter), fs, cfg.fps, cfg.silentDur);
at = @(pos) pb + slc.markTime(pos, opts.Words, opts.TextLength, speechSec);
if ~isempty(opts.Clicks)
    tp = pb + opts.Clicks(:)';
else
    tp = arrayfun(at, opts.MarkPos);
end
if cfg.pointerMode == "off", tp = zeros(1, 0); end
pointer = struct(t=num2cell(tp), x=0.5);
sounds = struct(t=arrayfun(at, reshape([opts.Sounds.pos], 1, []), UniformOutput=false), name=reshape({opts.Sounds.name}, 1, []));   % 印が無くても 2 つの大きさをそろえる (1×0)
clip = struct(start=0, dur=durF, fs=fs, speech=speech, pointer=pointer(:), sounds=sounds(:));
C = opts.Clips;
exact = ~isempty(C) && numel(C) >= k;
offset = 0; total = Inf;                         % 位置が分からなければ曲の始めから (終わりのフェードはしない)
if exact
    offset = C(k).start / cfg.fps;
    total = (C(end).start + C(end).dur) / cfg.fps;
end
mix = vs.soundLayers(clip, cfg, y, Offset=offset, Total=total, First=k);
end

function v = pick(v, default)
if isnan(v), v = default; end
end
