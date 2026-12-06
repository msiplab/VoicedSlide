function order = trainOrder(text, done, n)
% TRAINORDER  学習用の読み上げの文を録る順 (まず録る n 文を先に)
%
%   order = vs.trainOrder(T.read, done, 50)   % 文の番号 (= 保存するファイルの番号) を録る順に並べたもの
%
%   録ってある文を先に (そのまま数える)、続けて学習に効く文を貪欲に選ぶ (全部の文を録るのは
%   多すぎるので)。点数は
%     - まだ出ていない文字の 2-gram の数 / sqrt(文字数)  … 音の種類が広く出るように (似た文は後ろに)
%     - 「です」「ます」(「でした」「ました」「ません」「でしょう」も) で終わる文に +1.5  … 文の終わりが落ちるのを直すため
%     - 40 字を超える文は 0.3 倍  … 読み違いで × になりやすい
%     - 英字の残る文は 0.5 倍  … 読み方が揺れる (読み替え辞書の読みを渡す。2-gram が多くて先に選ばれやすい)
%   n 文を選んだ後は、残りを元の順 (セリフの順) に並べる (追加で録る文)。

arguments
    text string
    done logical
    n (1,1) double = 50
end
text = text(:); done = done(:);
N = numel(text);
order = find(done)';
seen = containers.Map("KeyType", "char", "ValueType", "logical");
for i = order, addGrams(text(i)); end
rest = find(~done)';
L = strlength(regexprep(text, '[\s、。，．,.！？!?「」]', ''));
latin = ~cellfun(@isempty, regexp(cellstr(text), '[A-Za-z]', 'once'));
polite = ~cellfun(@isempty, regexp(cellstr(text), '(です|ます|でした|ました|ません|でしょう|ましょう)[。！？!?]?$', 'once'));
while numel(order) < min(n, N) && ~isempty(rest)
    sc = zeros(size(rest));
    for k = 1:numel(rest)
        i = rest(k);
        g = grams(text(i));
        new = numel(g) - sum(cellfun(@(x) isKey(seen, x), g));
        sc(k) = new / sqrt(max(L(i), 1)) + 1.5 * polite(i);
        if L(i) > 40, sc(k) = 0.3 * sc(k); end
        if latin(i), sc(k) = 0.5 * sc(k); end
    end
    [~, k] = max(sc);
    order(end+1) = rest(k); %#ok<AGROW>
    addGrams(text(rest(k)));
    rest(k) = [];
end
order = [order, rest];

    function addGrams(t)
        for c = grams(t), seen(c{1}) = true; end
    end
end

function g = grams(t)
% 記号を除いた文字の 2-gram (重複なし)
c = char(regexprep(t, '[\s、。，．,.！？!?「」]', ''));
if numel(c) < 2, g = {}; return; end
g = unique(cellstr([c(1:end-1); c(2:end)]'))';
end
