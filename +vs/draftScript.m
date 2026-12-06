function text = draftScript(title, body, k, deckTitle, lang)
% DRAFTSCRIPT  スライドの文字からテンプレートでセリフの下書きを作る (半自動)
%
%   t = vs.draftScript("画像復元", ["劣化モデル", "逆フィルタ"], 3, "画像処理")
%   % → "このスライドでは、[*画像復元]について説明します。[*劣化モデル]。[*逆フィルタ]。"
%   t = vs.draftScript("Image restoration", "Degradation model", 3, "", "en")
%   % → "This slide covers [*Image restoration]. [*Degradation model]."
%
%   lang = "en" は英語の文型にする (スライドの文字をそのまま読むので、英語のスライド向け。
%   日本語のスライドを英語で説明するときは、日本語のセリフを vs.llmTranslate で翻訳する)。
%   1 枚目は表紙として「本日は「…」についてお話しします。」にする。
%   本文は 5 行まで読み上げる。長すぎる行 (40 文字超)、文字が 6 割未満の行 (数式・数値の断片)、
%   記号で始まる行 (前の行の続き) は使わない。
%   スライド上の語には [*...] を付け、読み上げに合わせてポインタが指すようにする。

arguments
    title string
    body string
    k double
    deckTitle string = ""
    lang string = "ja"
end

if lang == "en"
    w = struct(hello="Welcome.", today="Today, we will talk about ""%s"".", ...
        covers="This slide covers [*%s]. ", item="[*%s]. ", look="Please take a look at this slide.");
else
    w = struct(hello="本日はよろしくお願いします。", today="本日は「%s」についてお話しします。", ...
        covers="このスライドでは、[*%s]について説明します。", item="[*%s]。", look="このスライドをご覧ください。");
end
if k == 1
    t = title;
    if strlength(t) == 0, t = deckTitle; end
    if strlength(t) == 0, text = w.hello; return; end
    text = sprintf(w.today, t);
    return
end

text = "";
if strlength(title) > 0
    text = sprintf(w.covers, title);
end
n = 0;
for ln = body(:)'
    s = strtrim(regexprep(ln, '^([・•●○■□◆◇▶►\-–—*]|\d+[\.\)）]\s|\(\d+\)|[①-⑳])\s*', ''));
    s = regexprep(s, '[。．.、，,:：]+$', '');
    c = char(erase(s, whitespacePattern));
    letters = sum(isstrprop(c, "alpha"));
    if strlength(s) > 40 || letters < 2 || letters < 0.6 * numel(c) ...   % 数式や数値の断片
            || ~isstrprop(c(1), "alphanum")                              % 記号で始まる (行の続き)
        continue
    end
    text = text + sprintf(w.item, s);
    n = n + 1;
    if n >= 5, break; end
end
text = strtrim(string(text));
if text == "", text = w.look; end
end
