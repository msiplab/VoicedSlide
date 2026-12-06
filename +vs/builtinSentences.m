function T = builtinSentences(lang)
% BUILTINSENTENCES  学習用の声を録るときの組み込みの文 (資料のセリフが無くても録れるように)
%
%   T = vs.builtinSentences("ja")   % table: slide (いつも 0), text
%
%   resources/train_sentences_<lang>.txt (1 行 1 文、# の行と空行は読まない) を読む。文の終わり (です・ます・疑問文)、
%   高い音 (さ行・しゃ行)、息の当たる音 (ぱ行・た行・か行)、つ・ふ、拗音・長音・促音を含むように書いた 100 文。
%   設定［学習用の声で読む文］(cfg.trainText) が "builtin"、または "auto" でセリフが無いときに使う。

arguments
    lang string = "ja"
end
f = fullfile(vs.appRoot(), "resources", "train_sentences_" + lang + ".txt");
text = strings(0, 1);
if isfile(f)
    L = strtrim(readlines(f, Encoding="UTF-8"));
    text = L(strlength(L) > 0 & ~startsWith(L, "#"));
    text = unique(text, "stable");
end
slide = zeros(numel(text), 1);
T = table(slide, text);
end
