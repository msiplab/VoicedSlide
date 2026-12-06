function text = cleanNarration(text, slideText, maxChars, lang)
% CLEANNARRATION  LLM が書いたナレーションを整える
%
%   t = vs.cleanNarration(text, slideText)
%   t = vs.cleanNarration(text, slideText, 300)
%   t = vs.cleanNarration(text, slideText, 600, "en")   % 英語 (文末を . ! ? で判定)
%
%   - 改行・連続空白を 1 つの空白に、前後の引用符と、先頭の箇条書きの記号 (- ・ 1. など) を除く
%   - 崩れたポインタ指定を [*語] にそろえる: *語* / [語] / [*語*] / **語** → [*語]、余分な * は消す
%   - 印の直前に同じ語を書いた「語[*語]」は「[*語]」にする (qwen2.5 で多かった)
%   - スライド (slideText) にない語の [*...] と、同じ語の 2 回目以降の [*...] は外して、ただの文字にする
%     ([*読み|探す語] は探す語で判定する。英語のセリフに残った日本語の [*語] は [*|語] にする)
%   - ファイルのパスや URL を含む文 (画像の出典など) は除く
%   - 読み上げる文字数が maxChars (既定 300) を超えたら、超えない範囲の文末で切る

arguments
    text string
    slideText string
    maxChars double = 300
    lang string = "ja"
end

text = strtrim(regexprep(text, '\s+', ' '));
text = regexprep(text, '^["「『]|["」』]$', '');
text = regexprep(text, '^(-|・|•|\d+[.)．])\s*', '');                % 先頭の箇条書きの記号 (- ・ 1.)
text = replace(text, "**", "*");                                   % Markdown の太字
text = regexprep(text, '\[\*([^\]\[]*?)\*\]', '[*$1]');            % [*語*] → [*語]
text = regexprep(text, '(?<!\[)\*([^*\[\]\s][^*\[\]]*?)\*', '[*$1]'); % *語* → [*語]
text = regexprep(text, '\[(?!\*)([^\[\]|]+)\]', '[*$1]');           % [語] → [*語]
text = regexprep(text, '(?<!\[)\*', '');                           % 残った * を消す
onSlide = erase(slc.normText(slideText), whitespacePattern);
[tok, s] = regexp(text, '\[\*([^\]|]+)\]', 'tokens', 'start');        % 語[*語] → [*語]
for i = numel(tok):-1:1
    w = string(tok{i}{1}); b = extractBefore(text, s(i));
    if strlength(w) < 2, continue; end
    if endsWith(b, w + " "), b = extractBefore(b, strlength(b) - strlength(w)); end   % 英語: "model [*model]"
    if endsWith(b, w), b = extractBefore(b, strlength(b) - strlength(w) + 1); end
    text = b + extractAfter(text, s(i) - 1);
end

% 英語のセリフに残った日本語の [*語] は、読み上げずにその位置で指すだけ ([*|語]) にする
if lang == "en"
    text = regexprep(text, '\[\*([^\]|]*[^\x00-\x7F][^\]|]*)\]', '[*|$1]');
end
% [*読み|探す語] の探す語がスライドにないときは、読みだけを残す
[tok, s, e] = regexp(text, '\[\*([^\]|]*)\|([^\]]+)\]', 'tokens', 'start', 'end');
for i = numel(tok):-1:1
    if ~contains(onSlide, erase(slc.normText(string(tok{i}{2})), whitespacePattern))
        text = extractBefore(text, s(i)) + string(tok{i}{1}) + extractAfter(text, e(i));
    end
end

% スライドにない語の [*...] と、同じ語の 2 回目以降の [*...] を外す
[tok, s, e] = regexp(text, '\[\*([^\]|]+)\]', 'tokens', 'start', 'end');
words = cellfun(@(t) string(t{1}), tok);
for i = numel(tok):-1:1
    w = words(i);
    if ~contains(onSlide, erase(slc.normText(w), whitespacePattern)) || any(words(1:i-1) == w)
        text = extractBefore(text, s(i)) + w + extractAfter(text, e(i));
    end
end

% ファイルのパス・URL を含む文 (画像の出典など) は除く。長すぎるときは文末で切る
if lang == "en"
    parts = split(text, regexpPattern('(?<=[.!?])\s+'))' + " ";        % 英語の文末 (. ! ? と空白)
else
    parts = string(regexp(text, '[^。！？!?]+[。！？!?]*', 'match'));
end
parts = parts(cellfun(@isempty, regexp(cellstr(parts), ...
    'https?://|[\w.-]+[\\/][\w.\\/-]+\.(m|py|png|jpe?g|pdf)(?!\w)', 'once')));   % MATLAB では \b は境界でない
sep = ""; if lang == "en", sep = " "; end          % 英語は文の間に空白を入れる
keep = "";
for p = strtrim(parts)
    next = p; if strlength(keep) > 0, next = keep + sep + p; end
    if strlength(keep) > 0 && strlength(slc.parseMarkers(next)) > maxChars, break; end
    keep = next;
end
if strlength(keep) > 0, text = keep; end
end
