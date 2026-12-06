function [rules, refRule, maxChars] = narrationRules(lang)
% NARRATIONRULES  ナレーションを LLM に書かせるときの条件 (アプリ内の LLM と外部の生成 AI で共通)
%
%   [rules, refRule, maxChars] = vs.narrationRules("ja")
%
%   rules    : 条件の行 ("- ..." の string 列ベクトル)
%   refRule  : 参考セリフ (過去の講義での説明) を渡すときに足す条件
%   maxChars : 1 枚のナレーションの文字数の上限 (vs.cleanNarration で使う)

arguments
    lang string = "ja"
end

if lang == "en"
    rules = [
        "- 2 to 5 sentences, at most 80 words, in a clear spoken style"
        "- Do not just read the slide; add brief explanations for the audience. Do not invent facts that are not on the slide"
        "- Choose 1 to 3 important terms that appear verbatim on the slide and wrap each as [*term] (exactly as written on the slide). If the slide is in Japanese, write [*English reading|exact slide text]"
        "- Always use [*...] (a bracket followed by an asterisk). Do not use *term* or [term]"
        "- From the second slide on, do not open with greetings such as ""Today""; continue naturally from the previous slide"
        "- Do not read image credits, file names, paths, or URLs"
        "- Say formulas and symbols in words"
        ];
    refRule = [
        "- A ""Reference"" may be given: how the lecturer explained this topic in a past lecture (it may be a transcript and may be in another language)."
        "  Follow its way of explaining, wording, and examples where they fit this slide; its explanations may be used even if they are not on the slide. Ignore fillers and topics unrelated to this slide"
        ];
    maxChars = 600;
else
    rules = [
        "- です・ます調で、2〜5 文、全体で 250 文字以内"
        "- スライドの文言を読み上げるだけでなく、聞き手にわかるように補足する。スライドにないことは推測で書かない"
        "- スライド上にそのまま書かれている重要な語を 1〜3 個選び、ナレーション中で [*語] の形で囲む (語はスライドの表記と完全に一致させる)"
        "- 囲み方は必ず [*語] (角かっこの直後にアスタリスク) にする。*語* や [語] の形は使わない"
        "- 2 枚目以降は「本日は」「さて」などの導入で始めず、直前のスライドから自然につなぐ"
        "- 画像の出典、ファイル名、パス、URL は読み上げない"
        "- 数式や記号は読み上げやすい言葉にする"
        ];
    refRule = [
        "- 「過去の講義での説明」が与えられたら、講師のその説明の仕方・言い回し・例を、このスライドに合う範囲で生かす。そこにある補足は、スライドになくても使ってよい"
        "  (書き起こしの場合がある。言いよどみや口ぐせはまねず、スライドと関係のない話は入れない)"
        ];
    maxChars = 300;
end
end
