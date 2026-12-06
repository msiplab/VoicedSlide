function [S, slides] = importNarration(S, text, lang)
% IMPORTNARRATION  外部の生成 AI の返事 (「# slide 番号」で区切ったセリフ) を取り込む
%
%   [S, slides] = vs.importNarration(S, clipboard("paste"), "ja")
%
%   返事のうち、セリフが書かれているスライドだけを上書きする (ほかのスライドはそのまま)。
%   コードブロック (```) があればその中だけを読み、なければ最初の「# slide」から後ろを読む。
%   lang のセリフ (ja → text / en → textEn) に入れる。英語の返事で @en を付け忘れていても取り込む。
%   slides は取り込んだスライドの番号。

arguments
    S table
    text string
    lang string = "ja"
end

L = splitlines(join(text, newline));
fence = startsWith(strtrim(L), "```");
if nnz(fence) >= 2                       % コードブロックがあれば、その中だけを読む (前後の会話は捨てる)
    inside = mod(cumsum(fence), 2) == 1 & ~fence;
    L = L(inside);
else
    L = L(~fence);
end
first = find(~cellfun(@isempty, regexp(cellstr(L), "^\s*#{1,3}\s*(slide|スライド)?\s*\d+", 'once', 'ignorecase')), 1);
if isempty(first), error(vs.tr("「# slide 番号」の見出しが見つかりません。返事の形式を確認してください。")); end
f = string(tempname) + ".md";
c = onCleanup(@() delete(f));
fid = fopen(f, "w", "n", "UTF-8");
fprintf(fid, "%s\n", L(first:end));
fclose(fid);
R = slc.readScript(f, height(S));
v = slc.langVar(lang);
take = strlength(R.(v)) > 0;
if lang == "en" && ~any(take), take = strlength(R.text) > 0; R.textEn = R.text; end   % @en を付け忘れた返事
S.(v)(take) = R.(v)(take);
slides = find(take)';
end
