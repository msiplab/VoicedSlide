function [S, msgs] = generateScript(S, ctx, cfg, method, targets, progress, lang, slideRefs)
% GENERATESCRIPT  セリフを自動で作る (半自動: テンプレート / 全自動: LLM / 翻訳の下書き)
%
%   [S, msgs] = vs.generateScript(S, ctx, cfg, "template", 1:height(S))
%   [S, msgs] = vs.generateScript(S, ctx, cfg, "llm", find(S.text == ""), @(k, n) ...)
%   [S, msgs] = vs.generateScript(S, ctx, cfg, "llm", 1:5, [], "en")          % 英語で作る
%   [S, msgs] = vs.generateScript(S, ctx, cfg, "translate", 1:5, [], "en")    % 日本語 → 英語
%   [S, msgs] = vs.generateScript(S, ctx, cfg, "rewrite", 1:n, [], "ja", refs) % 講義の内容から書き直す
%       refs(k) はスライド k で講師が話した書き起こし (vs.lectureBySlide)。空のスライドはふつうの "llm"。
%       講義の書き起こしを渡すので、cfg.llmProvider が "ollama" (PC の中) のときだけ
%
%   method  : "template" (スライドの文字から下書き) / "llm" (LLM でナレーションを作る) /
%             "translate" (もう一方の言語のセリフを LLM で lang に翻訳する)
%   targets : 作るスライドの番号。既存のセリフは上書きする
%   lang    : 作るセリフの言語 ("ja" → S.text / "en" → S.textEn)。既定 "ja"
%   cfg.refFile (参考セリフ: 過去の講義のセリフや書き起こし) があれば、"llm" ではスライドごとに
%   関係の深い段落を選んで LLM に渡す (vs.readReference / vs.pickReference)。
%   LLM が使えない (アドオンがない・接続できない) 場合、"llm" はテンプレートで作り、
%   "translate" は何もせず、msgs に理由を残す。

arguments
    S, ctx, cfg, method, targets
    progress = []
    lang string = "ja"
    slideRefs string = strings(0, 1)
end

msgs = strings(0, 1);
if method == "rewrite" && cfg.llmProvider ~= "ollama"
    error("vs:rewrite", vs.tr("講義の内容から書き直すのは、LLM が Ollama (PC の中) のときだけです (講義の書き起こしを外に出さないため)。"));
end
n = height(S);
v = slc.langVar(lang);
src = "ja"; if lang == "ja", src = "en"; end
deckTitle = string(pdfinfo(cfg.pdfFile).Title);
if strlength(deckTitle) == 0, deckTitle = slc.slideText(ctx, 1); end
useLlm = method ~= "template";
refs = strings(0, 1);                            % 参考セリフ (cfg.refFile。全自動のときだけ使う)
if method == "llm" && isfield(cfg, "refFile") && strlength(cfg.refFile) > 0
    try
        refs = vs.readReference(cfg.refFile, cfg);
    catch e
        msgs(end+1) = vs.tr("参考セリフを読めませんでした: ") + e.message;
    end
end
refMax = 800; if lang == "en", refMax = 1500; end
for i = 1:numel(targets)
    k = targets(i);
    if ~isempty(progress), progress(i, numel(targets)); end
    if method == "translate"
        source = S.(slc.langVar(src))(k);
        if strlength(source) == 0, continue; end
        try
            t = vs.llmTranslate(source, src, lang, cfg);
        catch e
            msgs(end+1) = sprintf(vs.tr("スライド %d: LLM で翻訳できませんでした: %s"), k, e.message); %#ok<AGROW>
            if e.identifier == "vs:noLLM", return; end   % アドオンがなければ残りも無理
            continue
        end
        [title, body] = slc.slideText(ctx, k);       % 印をスライドの文字と照らし合わせて整える
        S.(v)(k) = vs.cleanNarration(t, join([title; body(:)], ""), 2000, lang);
        continue
    end
    [title, body] = slc.slideText(ctx, k);
    if useLlm
        prev = "";
        if k > 1, prev = slc.parseMarkers(S.(v)(k - 1)); end
        try
            if method == "rewrite" && k <= numel(slideRefs) && strlength(slideRefs(k)) > 0
                ref = slideRefs(k);
                if strlength(ref) > 4000, ref = extractBefore(ref, 4001); end   % 長すぎる説明は先頭から
                S.(v)(k) = vs.llmScript(title, body, k, n, deckTitle, prev, cfg, lang, ref, "rewrite");
                continue
            end
            ref = vs.pickReference(refs, [title; body(:)], refMax);
            S.(v)(k) = vs.llmScript(title, body, k, n, deckTitle, prev, cfg, lang, ref);
            continue
        catch e
            msgs(end+1) = vs.tr("LLM でセリフを作れませんでした: ") + e.message + ...
                vs.tr(" → テンプレートで作ります。"); %#ok<AGROW>
            useLlm = false;
        end
    end
    S.(v)(k) = vs.draftScript(title, body, k, deckTitle, lang);
end
end
