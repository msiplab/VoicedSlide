function parts = splitSubtitle(text, maxChars, lang)
% SPLITSUBTITLE  セリフを字幕 1 枚ずつに分割する
%
%   parts = vs.splitSubtitle("本日は概要を説明します。まず市場です。", 40)
%   parts = vs.splitSubtitle("Today we start. First, the market.", 80, "en")
%
%   日本語 ("ja"): 「。！？!?」で文に分け (末尾の「。」は字幕から外す)、maxChars を超える文は
%                  上限内の最後の「、」で、なければ maxChars 文字で切る。
%   英語 ("en")  : 「. ! ?」とその後の空白で文に分け、maxChars を超える文は
%                  上限内の最後の「, ; :」の後で、なければ最後の空白で切る (単語は分けない)。
%   中身は共通の部品 slc.splitSubtitle (1.7.1 から。AnimatedSlide の発表画面の字幕と同じ規則)。

arguments
    text     string
    maxChars double = 40
    lang     string = "ja"
end

parts = slc.splitSubtitle(text, maxChars, lang);
end
