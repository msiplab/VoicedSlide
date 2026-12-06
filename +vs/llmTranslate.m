function text = llmTranslate(text, from, to, cfg)
% LLMTRANSLATE  セリフを LLM で翻訳する (翻訳の下書き。人が確認して直す前提)
%
%   t = vs.llmTranslate("まず[*劣化モデル]を確認します。", "ja", "en", cfg)
%   % → "First, let us review the [*degradation model|劣化モデル]."
%
%   ポインタ指定 [*語] は、[*訳語|元の語] の形にして、スライド上の元の語を指し続けるようにする。
%   [*x,y] と [*-] はそのまま残す。

if strlength(strtrim(text)) == 0, return; end
names = struct(ja="Japanese", en="English");
sys = join([
    "You translate narration scripts for university lecture videos from " + names.(from) + " to " + names.(to) + "."
    "Rules:"
    "- Translate naturally for speech, keeping the meaning. Do not add or drop content"
    "- Pointer markers: convert [*X] to [*translation of X|X], keeping X exactly as is. Keep [*A|X] as [*translation of A|X]. Keep [*0.70,0.55] and [*-] unchanged and in the corresponding position"
    "- " + iff(to == "ja", "Use the polite です・ます style", "Use a clear spoken style")
    "- Output only the translation: no notes, quotes, or explanations"
    ], newline);
chat = vs.llmChat(sys, cfg);
out = string(generate(chat, text));
if ~inLanguage(out, to)                          % 翻訳されずに返ってきたら 1 回だけやり直す
    out = string(generate(chat, "Translate into " + names.(to) + " (output " + names.(to) + " only): " + text));
end
if ~inLanguage(out, to)
    error("vs:translate", vs.tr("翻訳結果が%sになっていません (モデル %s)"), ...
        iff(to == "en", vs.tr("英語"), vs.tr("日本語")), cfg.llmModel);
end
out = strtrim(regexprep(out, '\s+', ' '));
out = regexprep(out, '^["「『]|["」』]$', '');
% 崩れた印を直す ([X] → [*X]、*X* → [*X])。スライド上の語の確認は使うとき (ポインタ確認) に行う
out = regexprep(out, '(?<!\[)\*([^*\[\]\s][^*\[\]]*?)\*', '[*$1]');
out = regexprep(out, '\[(?!\*)([^\[\]]+)\]', '[*$1]');
text = out;
end

function tf = inLanguage(t, lang)
% 印 [*...] を除いた本文が、その言語らしいか (英語: ASCII が 8 割以上 / 日本語: 日本語の文字を含む)
c = char(regexprep(t, '\[\*[^\]]*\]', ''));
c = c(~isspace(c));
if isempty(c), tf = true; return; end
if lang == "en"
    tf = mean(c < 128) >= 0.8;
else
    tf = any(c >= char(12352) & c <= char(40959));   % ひらがな・カタカナ・漢字
end
end

function v = iff(c, a, b)
if c, v = a; else, v = b; end
end
