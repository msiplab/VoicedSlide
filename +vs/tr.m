function s = tr(s)
% TR  画面の文を画面の言語 (slc.uiLang) に訳す (日本語 / 英語)
%
%   s = vs.tr("日本語の文")   % 英語のときは resources/i18n_en.csv の英語。表にない文は日本語のまま
%   日本語の文がそのまま鍵になる (コードの文と表の ja の列が 1 字も違わないこと)。sprintf の書式は訳してから数を入れる
%   (訳しても %d・%s などの数と順番を変えない)。LLM への依頼文・合成するセリフ・データの文は訳さない。

persistent map
if slc.uiLang() == "ja", return; end
if isempty(map)
    map = containers.Map("KeyType", "char", "ValueType", "any");
    f = fullfile(vs.appRoot(), "resources", "i18n_en.csv");
    if isfile(f)
        % 1 行に "日本語","English" (どちらも "" で囲む)。前後の空白も文の一部なので自分で分ける
        L = readlines(f, Encoding="UTF-8");        % fileread・readtable は 🔒 などの 4 バイトの文字を壊す (readlines は壊さない)
        t = regexp(L(2:end), '^"((?:[^"]|"")*)","((?:[^"]|"")*)"$', "tokens", "once");
        for i = 1:numel(t)
            if isempty(t{i}), continue; end
            ja = replace(string(t{i}{1}), '""', '"'); en = replace(string(t{i}{2}), '""', '"');
            if strlength(en) > 0, map(char(ja)) = en; end
        end
    end
end
if isstring(s) && ~isscalar(s), s = arrayfun(@vs.tr, s); return; end
if isKey(map, char(s))
    e = map(char(s));
    if ischar(s), s = char(e); else, s = e; end
else
    s = slc.tr(s);
end
end
