function [ref, idx] = pickReference(P, query, maxChars)
% PICKREFERENCE  参考セリフの段落から、スライドの文字とよく重なるものを選ぶ
%
%   ref = vs.pickReference(P, "ウェーブレット変換 多重解像度", 800)
%   [ref, idx] = vs.pickReference(...)     % idx: 選んだ段落の番号 (元の順)
%
%   P     : vs.readReference の段落
%   query : スライドのタイトルと本文
%   語の重なりを、日本語などは 2 文字ずつ、英数字は単語で数え、多くの段落に出る語ほど軽くする (idf)。
%   重なりの大きい段落から、合計が maxChars 文字以内になるまで選び、元の順に改行でつなぐ。
%   ひらがなだけの 2 文字 (助詞・語尾) は数えない。共通する語が 2 つ未満の段落は選ばない。

arguments
    P string
    query string
    maxChars double = 800
end

ref = ""; idx = zeros(0, 1);
P = P(:);
if isempty(P) || strlength(join(query, "")) == 0, return; end
q = unique(tokens(join(query, " ")));
if isempty(q), return; end
T = arrayfun(@(p) unique(tokens(p)), P, UniformOutput=false);
allTok = vertcat(T{:});
df = arrayfun(@(t) sum(allTok == t), q);              % その語を含む段落の数
w = log((numel(P) + 1) ./ (df + 0.5));
score = zeros(numel(P), 1); hits = zeros(numel(P), 1);
for k = 1:numel(P)
    in = ismember(q, T{k});
    score(k) = sum(w(in));
    hits(k) = sum(in);
end
[s, ord] = sort(score, "descend");
ord = ord(s > 0 & hits(ord) >= 2);
total = 0;
for k = ord'
    if total + strlength(P(k)) > maxChars
        if isempty(idx) && maxChars > 0          % 1 段落目が長すぎる場合は切って使う
            idx = k; total = maxChars;
        end
        continue
    end
    idx(end+1, 1) = k; %#ok<AGROW>
    total = total + strlength(P(k));
end
idx = sort(idx);
if isempty(idx), return; end
parts = P(idx);
if strlength(join(parts, "")) > maxChars, parts = extractBefore(parts, maxChars + 1); end
ref = join(parts, newline);
end

function t = tokens(s)
t = vs.textTokens(s);
end
