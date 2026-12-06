function [clips, msgs, S] = makeTimeline(S, imgs, cfg, D, progress)
% MAKETIMELINE  音声の生成からポインタの決定まで、タイムライン (clips) を作る
%
%   [clips, msgs] = vs.makeTimeline(S, imgs, cfg, D)
%   [clips, msgs, S2] = vs.makeTimeline(S, imgs, cfg, D, @(k, n) ...)
%
%   1. cfg.pointerMode = "auto" なら、セリフに [*語] を自動で補う (S2 に反映)
%   2. vs.buildClips で音声とタイミングを作る
%   3. slc.resolvePointers でポインタの時刻と位置を決める
%   msgs は警告メッセージ (見つからない語・効果音など)。

arguments
    S, imgs, cfg, D
    progress = []
end

msgs = strings(0, 1);
ctx = [];
if cfg.pointerMode ~= "off"
    ctx = slc.pointerContext(cfg, imgs);
    msgs = [msgs; ctx.msgs];
    if cfg.pointerMode == "auto"
        v = slc.langVar(cfg.audioLang);          % 音声の言語のセリフに印を補う
        for k = 1:min(height(S), numel(imgs))
            if strlength(S.(v)(k)) == 0, continue; end
            [title, body] = slc.slideText(ctx, k);
            S.(v)(k) = slc.autoMarkers(S.(v)(k), [title; body]);
        end
    end
end

clips = vs.buildClips(S, imgs, cfg, D, fullfile(cfg.outDir, "audio"), progress);

info = pdfinfo(cfg.pdfFile);
ps = info.PageSize(:, 3:4) - info.PageSize(:, 1:2);
for k = 1:numel(clips)
    p = ps(min(k, end), :);
    clips(k).cb = slc.contentBox(p(1), p(2), cfg.width, cfg.height);
end

[clips, m] = slc.resolvePointers(clips, ctx, cfg);   % "off" なら空のイベントになる
msgs = [msgs; m(:)];

known = slc.soundNames(cfg.sfxDir);              % セリフの [!名前] で、見つからない効果音
for k = 1:numel(clips)
    for n = reshape(unique(string([clips(k).sounds.name]), "stable"), 1, [])   % 空の unique は 0×1 で、for が 1 回回る
        if ~ismember(n, known)
            msgs(end + 1, 1) = sprintf(vs.tr("スライド %d: 効果音 [!%s] が見つかりません (内蔵の chime・click・pop か、設定の［効果音のフォルダ］の音の名前)。"), k, n); %#ok<AGROW>
        end
    end
end
end
