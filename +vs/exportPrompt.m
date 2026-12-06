function text = exportPrompt(S, ctx, cfg, targets, lang, file)
% EXPORTPROMPT  外部の生成 AI (ChatGPT・Copilot・Claude など) に渡す依頼文を作る
%
%   text = vs.exportPrompt(S, ctx, cfg, 1:height(S), "ja")
%   text = vs.exportPrompt(S, ctx, cfg, targets, "en", "lecture_prompt.md")   % ファイルにも書く
%
%   依頼文には、条件 (vs.narrationRules)、返事の形式 (このアプリのセリフの .md 形式)、
%   スライドごとのタイトルと本文、今のセリフ、参考セリフ (cfg.refFile があれば vs.pickReference) を入れる。
%   返事は vs.importNarration で取り込むか、.md に保存して「セリフ読込…」で読み込む。

arguments
    S, ctx, cfg, targets
    lang string = "ja"
    file string = ""
end

n = height(S);
v = slc.langVar(lang);
if isfield(cfg, "localOnly") && cfg.localOnly
    error("slc:localOnly", vs.tr("「ローカルだけで処理する」がオンなので、外部の生成 AI への依頼文は書き出しません。"));
end
deckTitle = string(pdfinfo(cfg.pdfFile).Title);
if strlength(deckTitle) == 0, deckTitle = slc.slideText(ctx, 1); end
refs = strings(0, 1);
if isfield(cfg, "refFile") && strlength(cfg.refFile) > 0
    refs = vs.readReference(cfg.refFile, cfg);
end
[rules, refRule] = vs.narrationRules(lang);
if ~isempty(refs), rules = [rules; refRule]; end

if lang == "en"
    L = ["# Request: narration scripts for a lecture video", "", ...
        sprintf("Below is the text of the slides of a university lecture (%d slides in total, title: %s).", n, deckTitle), ...
        "Write an English narration for each slide listed below. If the PDF of the slides is attached, also use its figures and formulas.", ...
        "", "## Rules", rules', ...
        "- If ""Current narration"" is given, improve it instead of starting from scratch", "", ...
        "## Output format", ...
        "Output only the following (it is loaded into VoicedSlide as is). Do not add any preface or explanation.", "", ...
        "```markdown"];
    for k = targets(:)'
        L = [L, sprintf("# slide %d", k), "@en", sprintf("(English narration for slide %d)", k), ""]; %#ok<AGROW>
    end
    L = [L, "```", "", "## Slides"];
    lab = ["Title", "Text", "Current narration", "Reference (past lecture)"];
else
    L = ["# ナレーション原稿の作成依頼", "", ...
        sprintf("以下は、大学の講義スライド (全 %d 枚、資料のタイトル: %s) の各スライドの文字です。", n, deckTitle), ...
        "下に挙げた各スライドについて、講義動画のナレーション原稿を書いてください。スライドの PDF が添付されていれば、図や数式も参考にしてください。", ...
        "", "## 条件", rules', ...
        "- 「今のセリフ」があるスライドは、それを生かして直す", "", ...
        "## 出力の形式", ...
        "次の形式だけで出力してください (このまま VoicedSlide に読み込みます)。前置きや説明は書かないでください。", "", ...
        "```markdown"];
    for k = targets(:)'
        L = [L, sprintf("# slide %d", k), sprintf("(スライド %d のナレーション)", k), ""]; %#ok<AGROW>
    end
    L = [L, "```", "", "## スライド"];
    lab = ["タイトル", "本文", "今のセリフ", "過去の講義での説明"];
end
for k = targets(:)'
    [title, body] = slc.slideText(ctx, k);
    body = vs.llmBody(body);
    L = [L, "", sprintf("### slide %d", k), lab(1) + ": " + title, lab(2) + ":"]; %#ok<AGROW>
    if isempty(body), L(end+1) = "- (なし)"; else, L = [L, ("- " + body)']; end %#ok<AGROW>
    if strlength(S.(v)(k)) > 0, L(end+1) = lab(3) + ": " + S.(v)(k); end %#ok<AGROW>
    ref = vs.pickReference(refs, [title; body], 600);
    if strlength(ref) > 0, L = [L, lab(4) + ":", splitlines(ref)']; end %#ok<AGROW>
end
text = join(L, newline) + newline;
if strlength(file) > 0
    fid = fopen(file, "w", "n", "UTF-8");
    if fid < 0, error(vs.tr("書き込めません: %s"), file); end
    fprintf(fid, "%s", text);
    fclose(fid);
end
end
