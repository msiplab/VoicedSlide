function [G, msgs] = reviewSegments(G, ctx, cfg)
% REVIEWSEGMENTS  切り貼りした区間を LLM に読ませ、スライドの説明として通じる区間を選んで並べ直す
%
%   [G, msgs] = vs.reviewSegments(G, ctx, cfg)
%
%   スライドごとに、スライドの文字と区間の文 (番号付き) を LLM (cfg.llmProvider / cfg.llmModel) に渡し、
%   「話が通じる区間を、自然な順に並べた番号」を JSON ({"order": [3, 1, 2]}) で返させる。
%   返事の番号で、そのスライドの区間を並べ替え、入っていない区間は外す。返事が読めない・番号が
%   おかしい (範囲外・重複・空) ときは、そのスライドは元のまま。区間が 1 つのスライドは聞かない。
%   講義の文字起こしを渡すので、cfg.llmProvider は PC の中で動く "ollama" だけを使う (OpenAI には送らない)。

arguments
    G table
    ctx struct
    cfg struct
end
msgs = strings(0, 1);
if cfg.llmProvider ~= "ollama"
    msgs(end+1) = vs.tr("区間の見直しは、PC の中の LLM (Ollama) のときだけ行います (講義の文字起こしを外に出さないため)。");
    return
end
sys = "あなたは講義動画の編集者です。スライドの内容と、過去の講義の録音から切り出した区間の文が与えられます。" + ...
    "このスライドの説明として内容が合い、つなげて聞いたときに話が通じる区間を選び、自然な順に並べてください。" + ...
    "関係のない区間・話の途中で切れて意味が通じない区間・同じ内容の繰り返しは外してください。" + ...
    "返事は JSON だけで、{""order"": [区間の番号, ...]} の形にしてください。説明は書かないでください。";
chat = vs.llmChat(sys, cfg);
kept = 0; dropped = 0; changed = 0; failed = 0;
out = G([], :);
for k = unique(G.slide)'
    rows = find(G.slide == k);
    if numel(rows) < 2, out = [out; G(rows, :)]; continue; end %#ok<AGROW>
    [t, b] = slc.slideText(ctx, k);
    list = join(compose("[%d] %s", (1:numel(rows))', G.text(rows)), newline);
    prompt = "スライドのタイトル: " + t + newline + "スライドの本文: " + join(b(:), " / ") + newline + newline + ...
        "区間の文:" + newline + list;
    order = [];
    try
        reply = generate(chat, prompt);
        j = regexp(reply, '\{[^{}]*"order"[^{}]*\}', 'match', 'once');
        if ~isempty(j), order = jsondecode(j).order; end
    catch
    end
    order = round(double(order(:)'));
    if isempty(order) || any(order < 1 | order > numel(rows)) || numel(unique(order)) ~= numel(order)
        out = [out; G(rows, :)]; failed = failed + 1; %#ok<AGROW>
        continue
    end
    out = [out; G(rows(order), :)]; %#ok<AGROW>
    kept = kept + numel(order); dropped = dropped + numel(rows) - numel(order);
    changed = changed + ~isequal(order, 1:numel(rows));
end
G = out;
msgs(end+1) = sprintf(vs.tr("区間の見直し (LLM): %d 区間を残し、%d 区間を外しました。並べ替えたスライド %d 枚、返事が読めず元のままのスライド %d 枚。"), ...
    kept, dropped, changed, failed);
end
