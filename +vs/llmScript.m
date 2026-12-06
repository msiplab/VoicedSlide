function text = llmScript(title, body, k, n, deckTitle, prevText, cfg, lang, ref, mode)
% LLMSCRIPT  LLM でスライドのナレーションを作る (全自動)
%
%   t = vs.llmScript(title, body, k, n, deckTitle, prevText, cfg)         % 日本語
%   t = vs.llmScript(title, body, k, n, deckTitle, prevText, cfg, "en")   % 英語
%   t = vs.llmScript(..., "ja", ref)    % 参考セリフ (過去の講義の説明。vs.pickReference) を渡す
%   t = vs.llmScript(..., "ja", ref, "rewrite")   % ref (このスライドで講師が話した書き起こし) を書き直す
%
%   LLM は vs.llmChat で作る (LLMs with MATLAB アドオン: OpenAI / Ollama)。条件は vs.narrationRules。
%   スライド上の語を [*語] で囲ませる。出力は vs.cleanNarration で整える
%   (崩れた [*語] の修正、スライドにない語の [*...] を外す、長すぎる場合は文末で切る)。

arguments
    title, body, k, n, deckTitle, prevText, cfg
    lang string = "ja"
    ref string = ""
    mode string = "write"
end

[rules, refRule, maxChars] = vs.narrationRules(lang);
if lang == "en"
    head = ["You write narration scripts for university lecture videos."
            "From the text of a slide, write an English narration that explains the slide."
            "Rules:"];
    tail = "- Output only the narration: no headings, bullets, quotes, or explanations";
    labels = ["Deck title", "Slide", "Slide title", "Slide text", "Previous narration", "Reference (past lecture)"];
else
    head = ["あなたは大学の講義動画のナレーション原稿を書くアシスタントです。"
            "与えられたスライドの文字情報から、そのスライドを説明する日本語のナレーションを書いてください。"
            "条件:"];
    tail = "- 出力はナレーション本文だけにする。見出し・箇条書き・引用符・説明は付けない";
    labels = ["資料のタイトル", "スライド", "スライドのタイトル", "スライドの本文", "直前のスライドのナレーション", "過去の講義での説明"];
end
if mode == "rewrite" && strlength(ref) > 0       % 講義の内容から書き直す: 講師の説明を生かして筋の通ったセリフに
    [rules, maxChars] = rewriteRules(lang);
    if lang == "en"
        head = ["You write narration scripts for university lecture videos."
                "The ""Lecturer's explanation"" is a transcript of what the lecturer said while showing this slide."
                "Rewrite it into a coherent narration for this slide, keeping the lecturer's content, terms, examples, and order of explanation."
                "Rules:"];
    else
        head = ["あなたは大学の講義動画のナレーション原稿を書くアシスタントです。"
                "「講師の説明」は、講師がこのスライドを映しながら話した内容の書き起こしです。"
                "その内容・用語・例・説明の順序を生かして、このスライドのナレーションに書き直してください。"
                "条件:"];
    end
    labels(6) = ternary(lang == "en", "Lecturer's explanation (transcript)", "講師の説明 (書き起こし)");
    refRule = strings(0, 1);
end
sys = [head; rules; tail];
body = vs.llmBody(body);
prompt = sprintf("%s: %s\n%s %d / %d\n%s: %s\n%s:\n%s", labels(1), deckTitle, labels(2), k, n, ...
    labels(3), title, labels(4), join("- " + body(:), newline));
if strlength(prevText) > 0
    prompt = prompt + newline + labels(5) + ": " + prevText;
end
if strlength(ref) > 0
    sys = [sys; refRule];
    prompt = prompt + newline + labels(6) + ":" + newline + ref;
end
text = string(generate(vs.llmChat(join(sys, newline), cfg), prompt));
text = vs.cleanNarration(text, join([title; body(:)], ""), maxChars, lang);
end

function [rules, maxChars] = rewriteRules(lang)
% 講義の内容から書き直すときの条件 (ふつうのセリフより長めにして、講師の説明を多く残す)
if lang == "en"
    rules = [
        "- 3 to 8 sentences, at most 140 words, in a clear spoken style, in the lecturer's voice"
        "- Keep the lecturer's explanations, terms, and examples. Remove fillers, repetitions, digressions, and words that look misrecognized"
        "- Do not add facts that are neither in the transcript nor on the slide"
        "- Choose 1 to 3 important terms that appear verbatim on the slide and wrap each as [*term]. If the slide is in Japanese, write [*English reading|exact slide text]"
        "- Do not open with greetings; continue naturally from the previous slide"
        "- Say formulas and symbols in words"
        ];
    maxChars = 1000;
else
    rules = [
        "- です・ます調の話し言葉で、3〜8 文、全体で 450 文字以内。講師が話している口調にする"
        "- 講師の説明・用語・例をできるだけ残す。言いよどみ・繰り返し・脱線・聞き違いと思われる語は除き、スライドに合う形に直す"
        "- 書き起こしにもスライドにもないことは足さない"
        "- スライド上にそのまま書かれている重要な語を 1〜3 個選び、ナレーション中で [*語] の形で囲む (語はスライドの表記と完全に一致させる)"
        "- 囲み方は必ず [*語] (角かっこの直後にアスタリスク) にする。*語* や [語] の形は使わない"
        "- 「本日は」「さて」などの導入で始めず、直前のスライドから自然につなぐ"
        "- 数式や記号は読み上げやすい言葉にする"
        ];
    maxChars = 450;
end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
