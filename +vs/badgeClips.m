function b = badgeClips(clips, cfg)
% BADGECLIPS  合成音声の印を出すスライド (vs.writeVideo・vs.writeHtml が使う)
% 「合成音声」の印を出すスライド。cfg.synthBadge: "all" (合成音声のスライドすべて。既定) /
% "mixed" (講師の声と混ざるとき、または講師の声に似せた音声のとき。似せた声は本人と聞き違えられやすいので、いつも示す) / "off"
synth = false(numel(clips), 1);
if isfield(clips, "synth"), synth = reshape([clips.synth], [], 1); end
mode = "all"; if isfield(cfg, "synthBadge"), mode = cfg.synthBadge; end
human = ~synth & arrayfun(@(c) ~isempty(c.speech), clips(:));   % 録音・アフレコの声
switch mode
    case "all",   b = synth;
    case "off",   b = false(size(synth));
    otherwise,    b = synth & (any(human) | (isfield(cfg, "ttsEngine") && ismember(cfg.ttsEngine, ["sovits", "sbv2"])));
end
end
