function [S, G, msgs] = organizeRecordings(cfg, ctx, S, file, mode)
% ORGANIZERECORDINGS  過去の講義の録音を、新しいスライドに沿って整理し直す (区間の表とセリフを作る)
%
%   [S, G, msgs] = vs.organizeRecordings(cfg, ctx, S, "lecture_segments.csv")
%   [S, G, msgs] = vs.organizeRecordings(cfg, ctx, S, "lecture_segments.csv", "fill")
%       % 今の区間の表 (file) は残し、区間のないスライドだけを cfg.recordings の録音で埋めて書き足す
%
%   cfg.recordings : 録音と文字起こしのフォルダ・ファイル (";" で区切って複数)
%   ctx            : slc.pointerContext (スライドの文字を読むのに使う)
%   S              : 今のセリフ。tex の \narration や pptx のノートがあれば、照合の手がかりに足す
%   file           : 区間の表を保存する CSV
%   S は、区間の文をつないだものをセリフ (text) にして返す (字幕・ポインタの印に使う)。
%   区間のないスライドは元のセリフのまま (cfg.recFallback = "tts" なら、それを音声合成で読む)
%
%   流れ: vs.findRecordings → vs.transcriptUnits → vs.arrangeSegments → vs.writeSegments

arguments
    cfg struct
    ctx struct
    S table
    file string
    mode string {mustBeMember(mode, ["all", "fill"])} = "all"
end

paths = strtrim(split(cfg.recordings, ";"));
paths = paths(strlength(paths) > 0);
if isempty(paths), error(vs.tr("録音が指定されていません (「自動生成」タブの「録音」)。")); end
[R, msgs] = vs.findRecordings(paths, fullfile(cfg.outDir, "transcripts"));
if height(R) == 0
    error(vs.tr("録音と文字起こしの組が見つかりません。録音 (.m4a / .mp4 など) と文字起こし (.vtt / .srt / Whisper の .json) を同じフォルダに置いてください。"));
end
U = vs.transcriptUnits(R);
n = height(S);
% セリフのないスライドは、スライドの文字から説明文を作って照合の手がかりにする (区間がなければ、その説明文を
% 音声合成で読む)。LLM にはスライドの文字だけを渡す (参考セリフ = 過去の講義の文字起こしは渡さない)
empty = find(strlength(S.text) == 0)';
how = "none"; if isfield(cfg, "recDraft"), how = cfg.recDraft; end
if how == "auto", how = "llm"; end
if ~isempty(empty) && how ~= "none"
    c2 = cfg; c2.refFile = "";
    [S, gm] = vs.generateScript(S, ctx, c2, how, empty);
    msgs = [msgs; gm(:)];
    msgs(end+1, 1) = sprintf(vs.tr("セリフのない %d 枚は、スライドの文字から説明文を作って照合に使いました (%s)。区間がなければ、その説明文を読みます。"), ...
        numel(empty), ternary(how == "llm" && isempty(gm), "LLM", vs.tr("テンプレート")));
end
st = strings(n, 1);
for k = 1:n
    [title, body] = slc.slideText(ctx, k);
    st(k) = join([title; body(:); slc.parseMarkers(S.text(k))], " ");
end
% 意味の近さ (Ollama の埋め込みモデル。PC の中)。使えなければ言葉の重なりだけで割り当てる
sim = [];
useEmbed = isfield(cfg, "recEmbed") && cfg.recEmbed ~= "off";
if useEmbed && height(U) > 0
    try
        sim = vs.textEmbed(U.text, cfg) * vs.textEmbed(st, cfg)';
    catch e
        msgs(end+1, 1) = vs.tr("意味の近さは使いませんでした (Ollama の埋め込みモデル ") + cfg.embedModel + vs.tr(" が使えません: ") + e.message + ")";
        sim = [];
    end
end
% 録画 (画面共有) があれば、文を話していたときに映っていたスライドを強い手がかりにする
shown = []; cue = true(height(U), 1);
useVideo = ~isfield(cfg, "recVideo") || cfg.recVideo ~= "off";
if useVideo && exist("ocr", "file") > 0
    [shown, hasVideo, vmsgs] = vs.videoCues(U, R, ctx, cfg);
    msgs = [msgs; vmsgs(:)];
    if any(hasVideo)
        cue = ~hasVideo | any(shown > 0, 2);     % 録画があるのに手がかりのない文は使わない (既定)
        if isfield(cfg, "recVideoOnly") && ~cfg.recVideoOnly, cue(:) = true; end
        msgs(end+1, 1) = sprintf(vs.tr("録画から、映っていたスライドが分かった文 %d・直前のスライドを引き継いだ文 %d、手がかりがなく使わない文 %d。"), ...
            nnz(any(shown == 1, 2)), nnz(any(shown == 0.5, 2) & ~any(shown == 1, 2)), nnz(~cue));
    else
        shown = [];
    end
end
U = U(cue, :); if ~isempty(sim), sim = sim(cue, :); end
if ~isempty(shown), shown = shown(cue, :); end

old = [];
if mode == "fill" && isfile(file)
    old = vs.readSegments(file);
end
target = 1:n;
if ~isempty(old)
    target = setdiff(1:n, old.slide);
    used0 = false(height(U), 1);                 % 今の表で使っている文は使わない (同じ話が 2 回出ないように)
    mid = (U.start + U.end) / 2;
    for i = 1:height(old)
        used0 = used0 | (R.media(U.src) == old.media(i) & mid >= old.start(i) & mid <= old.end(i));
    end
    U = U(~used0, :);
    if ~isempty(sim), sim = sim(~used0, :); end
    if ~isempty(shown), shown = shown(~used0, :); end
end
if isempty(target)
    error(vs.tr("区間のないスライドはありません (埋めるものがありません)。"));
end
simT = []; if ~isempty(sim), simT = sim(:, target); end
shT = []; if ~isempty(shown), shT = shown(:, target); end
[G, info] = vs.arrangeSegments(U, R, st(target), maxSec=cfg.recMaxSec, similarity=simT, simWeight=0.5, shown=shT, shownWeight=3);
G.slide = reshape(target(G.slide), [], 1);       % 埋めるスライドだけで割り当て、番号を元に戻す
% 切り貼りした区間を LLM (PC の中の Ollama) に読ませ、話が通じる区間を選んで並べ直す
review = isfield(cfg, "recReview") && cfg.recReview ~= "off" && cfg.llmProvider == "ollama" && strlength(cfg.llmModel) > 0;
if review && height(G) > 0
    try
        [G, rm] = vs.reviewSegments(G, ctx, cfg);
        msgs = [msgs; rm(:)];
    catch e
        msgs(end+1, 1) = vs.tr("区間の見直しはしませんでした: ") + e.message;
    end
end
if ~isempty(old)
    added = height(G);
    G = [old; G];
    [~, ord] = sort(G.slide); G = G(ord, :);     % sort は安定なので、同じスライドの中の順は変わらない
    msgs(end+1, 1) = sprintf(vs.tr("区間のなかったスライドに、%d 区間を書き足しました。"), added);
end
vs.writeSegments(file, G);
t = vs.segmentText(G, n);
has = ismember((1:n)', G.slide);
S.text(has) = t(has);                            % 区間のないスライドは元のセリフのまま
used = info.unit > 0;
dur = sum(G.end - G.start);
total = sum(U.end - U.start);
msgs(end+1, 1) = sprintf(vs.tr("録音 %d 本・文 %d のうち %d を %d 枚のスライドに割り当てました (%.0f 秒 / 元の %.0f 秒)。"), ...
    height(R), height(U), sum(used), numel(unique(G.slide)), dur, total);
none = setdiff(1:n, G.slide);
if ~isempty(none)
    how = vs.tr("無音で表示");
    if isfield(cfg, "recFallback") && cfg.recFallback == "tts", how = vs.tr("セリフがあれば音声合成で読む"); end
    msgs(end+1, 1) = vs.tr("録音の区間がないスライド (") + how + "): " + join(string(none), ", ");
end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
